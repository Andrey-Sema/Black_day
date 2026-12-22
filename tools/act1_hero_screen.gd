extends RefCounted
## Tool-only player policy for shelter, recovery and bounded sorties.
const EngineSortie = preload("res://tools/act1_engine_sortie.gd")

var recovering: Dictionary[int, bool] = {}
var return_gate: int = -1
var _returning_id: int = -1
var _proposed_gate: int = -1
var _last_order: int = -1
var _sortie := EngineSortie.new()


func order(w: SimWorld) -> SimCommand:
	_proposed_gate = -1
	if w.commander == null or w.commander.raid:
		return null
	if _sortie.active():
		return _sortie.order(w)
	var wall := w.siege.fortress
	if return_gate >= 0:
		var previous := w.get_squad(_returning_id)
		var passage := wall.segment(return_gate)
		if (
			previous == null
			or not previous.is_alive()
			or passage == null
			or passage.captured
			or _on_inner_side(wall, passage, previous)
		):
			return_gate = -1
	var tune := w.db.rules.act1_bot
	for s in w.allied_squads(0):
		if not _actor(s) or (return_gate >= 0 and s.id != _returning_id):
			continue
		var gate := _gate(wall, s.anchor, true)
		var danger := _danger(w, s.anchor, s)
		if gate != null:
			danger = danger or _danger(w, wall.center(gate), s)
		_mark_recovery(w, s, danger)
		var needs_rest := recovering.has(s.id)
		var point := Vector2.INF
		if wall.open_approach(s.anchor):
			if not danger and not needs_rest:
				continue
			var passage := _gate(wall, s.anchor, false)
			if passage != null:
				# Fractional clicks use the ordinary formation crossing path.
				point = _inner(w, passage, s) + Vector2(0.25, 0)
				_proposed_gate = passage.index
		elif needs_rest:
			point = _infirmary(w, s)
		# A healthy hero inside the curtain keeps the player's existing cover.
		# Do not pull him toward a different gate solely because pressure changed.
		if not point.is_finite() or _arrived(s, point):
			continue
		if not needs_rest and _last_order >= 0 and w.tick - _last_order < tune.order_cooldown_ticks:
			continue
		# Regular move is the click the native owner supports through the gate.
		# No outside attack/undocumented retreat packet is synthesized here.
		return MoveCommand.create(w.tick + 1, PackedInt32Array([s.id]), point)
	return _sortie.order(w)


func watches_sortie() -> bool:
	return _sortie.watches_tick()


func protected_gate() -> int:
	var sortie_gate := _sortie.protected_gate()
	if sortie_gate >= 0:
		return sortie_gate
	return return_gate if return_gate >= 0 else _proposed_gate


func acted_at(tick: int) -> bool:
	return _last_order == tick


func accepted(cmd: SimCommand, tick: int) -> void:
	if _sortie.accept(cmd, tick):
		_last_order = tick
		return
	if cmd is MoveCommand:
		_last_order = tick
		if _proposed_gate >= 0:
			return_gate = _proposed_gate
			_returning_id = (cmd as MoveCommand).squad_ids[0]


func _mark_recovery(w: SimWorld, s: SimSquad, danger: bool) -> void:
	var tune := w.db.rules.act1_bot
	var hp := 100
	for u in s.members:
		if u.is_alive():
			hp = mini(hp, floori(100.0 * u.hp / maxi(1, u.max_hp)))
	if hp <= (tune.hero_heavy_retreat if danger else tune.hero_light_retreat):
		recovering[s.id] = danger or recovering.get(s.id, false)
	if recovering.has(s.id):
		var resume := (
			tune.hero_heavy_return if danger or recovering[s.id] else tune.hero_light_return
		)
		if hp >= resume:
			recovering.erase(s.id)


static func _inner(w: SimWorld, gate: SiegeSegment, s: SimSquad) -> Vector2:
	var padding := s.def.radius * w.db.rules.act1_bot.retreat_padding
	var wall := w.siege.fortress
	var court := wall.courtyard_bounds().grow(-padding * 0.5)
	return wall.face(gate, 0, padding).clamp(court.position, court.end).round()


static func _actor(s: SimSquad) -> bool:
	return (
		s.is_alive()
		and not s.routed
		and not s.autonomous_guard
		and not s.def.flyer
		and s.wall_section < 0
		and not s.def.is_ranged()
		and s.def.has_tag(&"hero")
	)


static func _gate(wall: SiegeFortress, at: Vector2, include_closed: bool = false) -> SiegeSegment:
	var best: SiegeSegment
	for gate in wall.gates:
		if (not include_closed and not gate.passable()) or gate.captured:
			continue
		if wall.open_approach(at) and wall.west_section(gate.index) != (at.x < wall.x):
			continue
		if (
			best == null
			or at.distance_squared_to(wall.center(gate)) < at.distance_squared_to(wall.center(best))
		):
			best = gate
	return best


static func _danger(w: SimWorld, at: Vector2, s: SimSquad) -> bool:
	var wings := Vector2.ZERO
	var count := 0
	var archers := 0
	for e in w.allied_squads(1):
		if not e.is_alive() or e.routed:
			continue
		var delta := e.anchor - at
		if e.def.is_ranged() and delta.length() < e.def.attack_range + e.def.radius + s.def.radius:
			archers += e.members.size()
			if archers >= w.db.rules.act1_bot.hero_ranged_pressure:
				return true
		if delta.length() <= s.def.sight_range * 0.5:
			wings += delta.normalized()
			count += 1
	return count >= 2 and wings.length() < count * 0.65


static func _infirmary(w: SimWorld, s: SimSquad) -> Vector2:
	var court := w.siege.fortress.courtyard_bounds()
	var best: SimSquad
	for h in w.allied_squads(0):
		if (
			not h.is_alive()
			or h.routed
			or not h.def.has_tag(&"healer")
			or not court.has_point(h.anchor)
		):
			continue
		if (
			best == null
			or h.anchor.distance_squared_to(s.anchor) < best.anchor.distance_squared_to(s.anchor)
		):
			best = h
	if best != null:
		return best.anchor.round()
	if not court.has_point(s.anchor):
		var gate := _gate(w.siege.fortress, s.anchor, false)
		if gate != null:
			return (
				w
				. siege
				. fortress
				. face(gate, 0, s.def.radius * w.db.rules.act1_bot.retreat_padding)
				. round()
			)
	return Vector2.INF


static func _on_inner_side(wall: SiegeFortress, gate: SiegeSegment, s: SimSquad) -> bool:
	var side := 1.0 if wall.west_section(gate.index) else -1.0
	return (s.anchor.x - wall.center(gate).x) * side >= wall.half_width + s.def.radius


static func _heading_to(s: SimSquad, point: Vector2) -> bool:
	return (
		s.order in [SimSquad.Order.MOVE, SimSquad.Order.RETREAT]
		and s.order_point.distance_to(point) <= s.def.radius
	)


static func _arrived(s: SimSquad, point: Vector2) -> bool:
	return s.anchor.distance_to(point) <= s.def.radius * 2.0 or _heading_to(s, point)
