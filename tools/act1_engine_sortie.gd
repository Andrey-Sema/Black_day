extends RefCounted
## A bounded anti-artillery outing from an already occupied gate post. Route
## safety is re-evaluated on each published tick while the hero is exposed.
enum Phase { IDLE, OPENING, LEAVING, ENGAGING, RETURNING, DONE }

const A := SiegeCommand.Action
const STAGING_GUARD_SECONDS := 1.25

var phase := Phase.IDLE
var _next := Phase.IDLE
var _choice: Leg
var _proposed: Leg
var _command: SimCommand
var _expiry := 0
var _hp := 0
var _proposed_hp := 0
var _window := 0
var _observing := false


class Leg:
	var squad: int
	var gate: int
	var engine: int
	var home: Vector2
	var outside: Vector2
	var opened_by_us: bool
	var score: float


func active() -> bool:
	return phase not in [Phase.IDLE, Phase.DONE]


func watches_tick() -> bool:
	return _observing or active()


func protected_gate() -> int:
	return _choice.gate if _choice != null and phase != Phase.DONE else -1


func order(w: SimWorld) -> SimCommand:
	_command = null
	_proposed = null
	_observing = false
	_window = w.db.rules.act1_bot.hero_sortie_window_ticks
	if w.commander == null or w.commander.raid:
		return null
	if phase == Phase.IDLE:
		_proposed = _pick(w)
		if _proposed != null:
			_command = _start(w, _proposed)
	elif phase != Phase.DONE:
		_command = _continue(w)
	return _command


func accept(cmd: SimCommand, tick: int) -> bool:
	if _command != cmd:
		return false
	if _proposed != null:
		_choice = _proposed
		_expiry = tick + _window
	if _next == Phase.ENGAGING:
		_hp = _proposed_hp
	phase = _next
	return true


func _start(w: SimWorld, leg: Leg) -> SimCommand:
	var gate := w.siege.fortress.segment(leg.gate)
	if not gate.passable():
		_next = Phase.OPENING
		return SiegeCommand.create(w.tick + 1, A.OPEN_GATE, gate.index)
	_next = Phase.LEAVING
	return _move(w, leg.squad, leg.outside)


func _continue(w: SimWorld) -> SimCommand:
	var wall := w.siege.fortress
	var gate := wall.segment(_choice.gate)
	var squad := w.get_squad(_choice.squad)
	if squad == null or not squad.is_alive():
		return _close(w, gate)
	var engine := w.siege.get_machine(_choice.engine)
	if phase == Phase.OPENING:
		return _opening(w, gate, squad, engine)
	if phase == Phase.RETURNING:
		return _returning(w, gate, squad)
	var safe := _target(w, gate, squad, engine, phase == Phase.ENGAGING)
	if phase == Phase.LEAVING:
		return _leaving(w, gate, squad, engine, safe)
	# Others shoot at the gun too: only the hero's own blow ends the outing.
	var struck := engine.hp < _hp and squad.members[0].cooldown_ticks > 0
	if not safe or struck or w.tick >= _deadline(squad):
		_next = Phase.RETURNING
		return _move(w, squad.id, _choice.home)
	return null


func _opening(w: SimWorld, gate: SiegeSegment, squad: SimSquad, engine: SiegeMachine) -> SimCommand:
	if not gate.passable() or w.tick >= _expiry or not _target(w, gate, squad, engine):
		return _close(w, gate)
	_next = Phase.LEAVING
	return _move(w, squad.id, _choice.outside)


func _leaving(
	w: SimWorld, gate: SiegeSegment, squad: SimSquad, engine: SiegeMachine, safe: bool
) -> SimCommand:
	var wall := w.siege.fortress
	var dist := (squad.anchor - wall.center(gate)).dot(wall.outward(gate))
	if dist < wall.half_width + squad.def.radius:
		if dist < -wall.half_width - squad.def.radius and (w.tick >= _expiry or not safe):
			_next = Phase.RETURNING
			return _move(w, squad.id, _choice.home)
		return null
	if not safe or w.tick >= _deadline(squad):
		_next = Phase.RETURNING
		return _move(w, squad.id, _choice.home)
	_next = Phase.ENGAGING
	_proposed_hp = engine.hp
	return SiegeCommand.create(w.tick + 1, A.ATTACK_ENGINE, engine.id, PackedInt32Array([squad.id]))


func _returning(w: SimWorld, gate: SiegeSegment, squad: SimSquad) -> SimCommand:
	var wall := w.siege.fortress
	var distance := (wall.center(gate) - squad.anchor).dot(wall.outward(gate))
	if distance >= wall.half_width + squad.def.radius * 2.0:
		return _close(w, gate)
	return null


func _close(w: SimWorld, gate: SiegeSegment) -> SimCommand:
	_next = Phase.DONE
	if _choice.opened_by_us and gate.passable() and gate.hp > 0 and not gate.captured:
		var wall := w.siege.fortress
		for squad in w.allied_squads(0):
			if (
				squad.is_alive()
				and squad.wall_section < 0
				and (squad.anchor - wall.center(gate)).dot(wall.outward(gate)) > wall.half_width
			):
				phase = Phase.DONE
				return null
		return SiegeCommand.create(w.tick + 1, A.CLOSE_GATE, gate.index)
	phase = Phase.DONE
	return null


func _deadline(squad: SimSquad) -> int:
	var back := squad.anchor.distance_to(_choice.home) / maxf(1.0, squad.def.speed)
	return _expiry - ceili(back * SimWorld.TICK_RATE) - SimWorld.TICK_RATE


func _pick(w: SimWorld) -> Leg:
	var wall := w.siege.fortress
	var best: Leg
	for squad in w.allied_squads(0):
		if not _actor(w, squad):
			continue
		for gate in wall.gates:
			var pad := wall.half_width + 3.0 * squad.def.radius
			var normal := wall.outward(gate)
			var center := wall.center(gate)
			var home := (center - normal * pad).round() + Vector2(0.25, 0.0)
			if squad.anchor.distance_to(home) > 2.0 * squad.def.radius:
				continue
			for engine in w.siege.machines:
				if _arriving(w, gate, squad, engine):
					_observing = true
				if not _target(w, gate, squad, engine):
					continue
				var score := (engine.pos.distance_to(home) * 2.0) / maxf(1.0, squad.def.speed)
				if (
					score * SimWorld.TICK_RATE + squad.def.attack_interval_ticks
					> w.db.rules.act1_bot.hero_sortie_window_ticks
				):
					continue
				if (
					best != null
					and (
						score > best.score
						or (is_equal_approx(score, best.score) and engine.id >= best.engine)
					)
				):
					continue
				best = Leg.new()
				best.squad = squad.id
				best.gate = gate.index
				best.engine = engine.id
				best.home = home
				best.outside = (center + normal * pad).round() + Vector2(0.25, 0.0)
				best.opened_by_us = not gate.passable()
				best.score = score
	return best


static func _actor(w: SimWorld, s: SimSquad) -> bool:
	if (
		not s.is_alive()
		or s.routed
		or s.autonomous_guard
		or s.def.flyer
		or s.def.is_ranged()
		or s.wall_section >= 0
	):
		return false
	if not s.def.has_tag(&"hero"):
		# Ordinary cavalry take a wider formation; leave them in reserve for now.
		return false
	if (
		s.members.is_empty()
		or s.members.size() * 100 < s.def.squad_size * w.db.rules.act1_bot.hero_heavy_return
	):
		return false
	for member in s.members:
		if (
			member.withdrawing
			or member.hp * 100 < member.max_hp * w.db.rules.act1_bot.hero_heavy_return
		):
			return false
	return true


static func _target(
	w: SimWorld, gate: SiegeSegment, s: SimSquad, m: SiegeMachine, engaging := false
) -> bool:
	if not BatteryFocusCommand.artillery(m) or m.state != SiegeMachine.State.WORK:
		return false
	if gate.state() != SiegeSegment.State.INTACT or not gate.grate_raised or gate.captured:
		return false
	if not _aligned(w, gate, s, m):
		return false
	var center := w.siege.fortress.center(gate)
	var retreat_threshold := (
		w.db.rules.act1_bot.hero_heavy_retreat
		if engaging
		else w.db.rules.act1_bot.hero_heavy_return
	)
	for member in s.members:
		if member.withdrawing or member.hp * 100 < member.max_hp * retreat_threshold:
			return false
	if not engaging:
		return _clear(w, s, center, m.pos) and not _battery(w, m)
	# Project only the next watched tick plus two ticks of command margin, not
	# movement into the target's center before the hero can already strike.
	var horizon := 3.0 / SimWorld.TICK_RATE
	var tip := s.anchor.move_toward(m.pos, s.def.speed * horizon)
	return _clear(w, s, center, tip, horizon) and not _battery(w, m)


## An actual approaching gun near this gate warrants looking on the next tick.
## This opens nothing: the full working-gun route check must still pass.
static func _arriving(w: SimWorld, gate: SiegeSegment, s: SimSquad, m: SiegeMachine) -> bool:
	if (
		not BatteryFocusCommand.artillery(m)
		or m.state != SiegeMachine.State.APPROACH
		or gate.state() != SiegeSegment.State.INTACT
		or gate.captured
	):
		return false
	var depth := m.pos.distance_to(w.siege.fortress.center(gate))
	var pace := s.def.speed / SimWorld.TICK_RATE
	return (
		depth * 2.0 <= pace * w.db.rules.act1_bot.hero_sortie_window_ticks
		and _aligned(w, gate, s, m)
	)


static func _aligned(w: SimWorld, gate: SiegeSegment, s: SimSquad, m: SiegeMachine) -> bool:
	var wall := w.siege.fortress
	var center := wall.center(gate)
	var line := wall.passage_band(gate)
	var room := minf(m.pos.y - line.x, line.y - m.pos.y)
	return (
		room > s.def.radius + 2.0
		and (m.pos - center).dot(wall.outward(gate)) > wall.half_width
		and wall.west_section(m.target_section) == wall.west_section(gate.index)
		and (w.water == null or not w.water.blocked(center, m.pos, s.def.radius))
	)


static func _clear(
	w: SimWorld, s: SimSquad, center: Vector2, target: Vector2, guard := STAGING_GUARD_SECONDS
) -> bool:
	for unit in w.units:
		if unit.team == 0 or not unit.is_alive():
			continue
		var point := Geometry2D.get_closest_point_to_segment(unit.pos, center, target)
		var attack := unit.def.attack_range + s.def.radius + unit.def.radius
		if unit.pos.distance_to(point) < attack + unit.def.speed * guard:
			return false
	return true


static func _battery(w: SimWorld, m: SiegeMachine) -> bool:
	for tower: SiegeTower in w.siege.towers.values():
		if not BatteryFocusCommand.can_order(w, tower) or tower.sabotaged_until > w.tick:
			continue
		if w.supplies == null or w.supplies.powder < tower.powder_cost(w.db.rules.economy):
			continue
		var pos := tower.point(w.siege.fortress)
		if pos.distance_to(m.pos) > TowerLines.reach(w.siege, tower):
			continue
		if (
			tower.auto_can_face(m.pos - pos)
			if tower.automatic_gun(w.siege)
			else tower.covers(pos, m.pos)
		):
			return true
	return false


static func _move(w: SimWorld, id: int, point: Vector2) -> MoveCommand:
	return MoveCommand.create(w.tick + 1, PackedInt32Array([id]), point)
