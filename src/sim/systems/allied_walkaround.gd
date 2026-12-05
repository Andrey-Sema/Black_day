class_name AlliedWalkaround
extends RefCounted
## A player move should route around a settled friendly formation, not advance its
## invisible anchor through the formation and leave every soldier behind.
## Only local, two-leg detours; walls and closed gates keep their own routing.

const PROBE_INTERVAL := 10
const LOOK_AHEAD := 190.0
const MAX_LATERAL := 195.0
const SKIN := 12.0
const ARRIVAL := 1.0


static func waypoint(
	world: SimWorld, squad: SimSquad, goal: Vector2, geometric: Vector2
) -> Vector2:
	if not world.allied_walkaround or squad.team != int(world.attacker_controlled):
		return geometric
	if squad.def.flyer or squad.wall_section >= 0 or not geometric.is_equal_approx(goal):
		clear(squad)
		return geometric
	if world.siege != null:
		var wall := world.siege.fortress
		if wall.side(squad.anchor) != wall.side(goal):
			clear(squad)
			return geometric  # the gate/ending segment owns passage routing
	if squad.ally_exit.is_finite():
		if squad.ally_side.is_finite():
			if squad.anchor.distance_squared_to(squad.ally_side) > ARRIVAL:
				return squad.ally_side
			squad.ally_side = Vector2.INF
		if squad.anchor.distance_squared_to(squad.ally_exit) > ARRIVAL:
			return squad.ally_exit
		clear(squad)
	if (world.tick + squad.id) % PROBE_INTERVAL != 0:
		return geometric
	_plan(world, squad, goal)
	return squad.ally_side if squad.ally_side.is_finite() else geometric


static func clear(squad: SimSquad) -> void:
	squad.ally_side = Vector2.INF
	squad.ally_exit = Vector2.INF


static func _plan(world: SimWorld, squad: SimSquad, goal: Vector2) -> void:
	var from := squad.anchor
	var offset := goal - from
	var length := offset.length()
	var half := maxf(squad.def.radius, squad.width() * 0.5)
	if length < half + 32.0:
		return
	var direction := offset / length
	var across := direction.orthogonal()
	var reach := minf(LOOK_AHEAD, length - squad.def.radius)
	var nearby: Array[SimUnit] = []
	world.grid.query_radius(from, LOOK_AHEAD + MAX_LATERAL, nearby)
	var far := 0.0
	var low := 0.0
	var high := 0.0
	var blocked := false
	for unit in nearby:
		if unit.team != squad.team or unit.squad_id == squad.id or not unit.is_alive():
			continue
		if unit.z > 0.0 or unit.def.flyer or unit.def.civilian or unit.is_engaged():
			continue
		var owner := world.get_squad(unit.squad_id)
		if owner == null or owner.order != SimSquad.Order.NONE or owner.mode != SimSquad.Mode.HOLD:
			continue
		var delta := unit.pos - from
		var forward := delta.dot(direction)
		var lateral := delta.dot(across)
		var guard := unit.def.radius + half + SKIN
		if forward < -unit.def.radius or forward > reach or absf(lateral) > MAX_LATERAL:
			continue
		blocked = blocked or absf(lateral) < guard
		far = maxf(far, forward + unit.def.radius)
		low = minf(low, lateral - guard)
		high = maxf(high, lateral + guard)
	if not blocked:
		return
	var best := INF
	var next := minf(length, far + half + SKIN)
	for lateral: float in [low, high]:
		if absf(lateral) > MAX_LATERAL:
			continue
		var side := from + across * lateral
		var exit := side + direction * next
		if (
			not _clear_leg(world, squad, from, side)
			or not _clear_leg(world, squad, side, exit)
			or not _clear_leg(world, squad, exit, goal)
		):
			continue
		var cost := absf(lateral) + exit.distance_to(goal)
		if cost < best:
			best = cost
			squad.ally_side = side
			squad.ally_exit = exit


static func _clear_leg(world: SimWorld, squad: SimSquad, from: Vector2, to: Vector2) -> bool:
	if not world.clamp_to_field(to).is_equal_approx(to):
		return false
	if world.siege == null:
		return true
	var radius := squad.def.radius
	var siege := world.siege
	var bumped := siege.fortress.ground_step(from, to, radius)
	if not bumped.is_equal_approx(to):
		return false
	return siege.works.is_empty() or siege.works.step(from, to, radius).is_equal_approx(to)
