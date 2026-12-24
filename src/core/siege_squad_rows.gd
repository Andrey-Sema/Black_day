extends RefCounted
## The rows of the C++ owner's display that speak of squads, written into the world: where a
## squad stands and what it was told to do. SiegeProjection writes them all, SiegeChanges only
## those that changed.

const Walk = preload("res://src/core/siege_walk_route.gd")


## Row [param at] of the squads; the caller refreshes the formation.
static func place_squad(s: SimSquad, r: PackedFloat64Array, at: int) -> void:
	s.anchor = Vector2(r[at + 1], r[at + 2])
	s.prev_anchor = Vector2(r[at + 3], r[at + 4])
	s.facing = Vector2(r[at + 5], r[at + 6])
	s.wall_section = int(r[at + 7])
	s.mode = int(r[at + 8]) as SimSquad.Mode
	s.target_squad_id = int(r[at + 9])
	s.fire_mode = int(r[at + 10]) as SimSquad.FireMode
	s.routed = r[at + 11] != 0
	s.resolve = int(r[at + 12])
	s.shock = int(r[at + 13])
	s.guard_until = int(r[at + 14])
	s.support_ready = int(r[at + 15])
	s.surge_until = int(r[at + 16])
	s.melee_ticks = int(r[at + 17])
	s.recharge_until = int(r[at + 18])
	s.climb_machine = int(r[at + 19])
	s.climb_at = int(r[at + 20])
	s.wall_since = int(r[at + 21])
	s.engine_ready = int(r[at + 22])
	s.rallies = int(r[at + 23])
	s.rally_until = int(r[at + 24])
	s.wall_place = int(r[at + 25])


## Back to a squad nobody told anything; tell() then tells it again.
static func forget_orders(w: SimWorld, s: SimSquad) -> void:
	s.order_queue.clear()
	s.front_files = 0
	s.order = SimSquad.Order.NONE
	s.order_target_id = -1
	if s.formation != FormationDef.Kind.TIGHT:
		s.set_formation(FormationDef.Kind.TIGHT, w.db.formations[FormationDef.Kind.TIGHT])
	s.order_prioritize_keep = false
	s.wall_modules.clear()
	s.shares_wall_slots = false
	WallPlaces.cancel_walk(s)


static func _postures(
	w: SimWorld, posture: PackedFloat64Array, pending: PackedFloat64Array
) -> bool:
	for at in range(0, posture.size(), 3):
		var s := w.get_squad(int(posture[at]))
		if s == null:
			return false
		s.stance = int(posture[at + 1]) as SimSquad.Stance
		s.has_hold_point = posture[at + 2] != 0
	for at in range(0, pending.size(), 8):
		var s := w.get_squad(int(pending[at]))
		if s == null:
			return false
		var order := SquadOrder.new(
			int(pending[at + 1]) as SimSquad.Order,
			Vector2(pending[at + 2], pending[at + 3]),
			Vector2(pending[at + 4], pending[at + 5]),
			int(pending[at + 6])
		)
		order.prioritize_keep = pending[at + 7] != 0
		s.order_queue.append(order)
	return true


static func _orders(w: SimWorld, r: PackedFloat64Array, status: PackedFloat64Array) -> bool:
	for at in range(0, status.size(), 3):
		var squad := w.get_squad(int(status[at]))
		var layout := int(status[at + 1]) as FormationDef.Kind
		if squad == null or not w.db.formations.has(layout):
			return false
		squad.set_formation(layout, w.db.formations[layout])
		squad.order_target_id = int(status[at + 2])
	for at in range(0, r.size(), 7):
		var s := w.get_squad(int(r[at]))
		if s == null:
			return false
		s.order = int(r[at + 1]) as SimSquad.Order
		s.order_point = Vector2(r[at + 2], r[at + 3])
		s.order_facing = Vector2(r[at + 4], r[at + 5])
		s.order_prioritize_keep = r[at + 6] != 0
	return true


## What the squads were told to do and where on the wall they stand, on squads just reset.
static func tell(w: SimWorld, p: Dictionary) -> bool:
	if (
		not _postures(w, p.postures as PackedFloat64Array, p.pending as PackedFloat64Array)
		or not _orders(w, p.intents as PackedFloat64Array, p.stances as PackedFloat64Array)
		or (
			p.has("frontages")
			and not preload("res://src/core/siege_frontage.gd").apply(w, p.frontages)
		)
	):
		return false
	var modules: PackedFloat64Array = p.modules
	for i in range(0, modules.size(), 2):
		var s := w.get_squad(int(modules[i]))
		var part := int(modules[i + 1])
		s.shares_wall_slots = s.shares_wall_slots or part < 0
		s.wall_modules.append(-part - 1 if part < 0 else part)
	var paths: PackedFloat64Array = p.path
	for i in range(0, paths.size(), 2):
		w.get_squad(int(paths[i])).wall_walk_path.append(int(paths[i + 1]))
	return not p.has("wall_walks") or Walk.apply(w, p.wall_walks as PackedFloat64Array)
