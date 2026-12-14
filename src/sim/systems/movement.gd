class_name Movement
extends RefCounted
## Moving bodies: steering towards a point, pushing overlapping bodies apart, and the
## motion counters that feed charges and bracing.

## Moving less than this share of full speed in a tick counts as standing still.
const STILL_THRESHOLD: float = 0.25
## Only movement at this share of full speed or more builds charge momentum.
const RUN_THRESHOLD: float = 0.6
## Momentum lost per standing tick: a charge fades over ~0.25 s instead of vanishing at once.
const RUN_DECAY_PER_STILL_TICK: int = 4
const MAX_PUSHES_PER_UNIT: int = 8
## A unit standing still this many ticks is "settled" and skips the overlap search.
const SETTLED_TICKS: int = 2
## Overlaps smaller than this are tolerated: avoids endless sub-pixel jostling.
const OVERLAP_TOLERANCE: float = 1.5
## A separation push is spread evenly over this many ticks. Each mover looks for overlaps every
## other tick, so a push spread over two ticks came in steps of two; spread over four, the
## pushes of successive looks overlap and the shove a soldier feels changes gently. Halved
## the reversals of a crowd (0.17.0).
const PUSH_TICKS: int = 4


## Moves [param unit] one tick towards [param point]; true when within [param stop_distance].
static func move_towards(
	world: SimWorld, unit: SimUnit, point: Vector2, stop_distance: float, speed_factor: float
) -> bool:
	var tunnel := unit.def.burrower and world.get_squad(unit.squad_id).tunnel_open
	var goal := point if world.siege == null else world.siege.unit_goal(unit, point, tunnel)
	var water := world.water if not unit.def.flyer and unit.z <= 0.0 else null
	# A wounded soldier's 8 px stop radius is larger than the 4 px clearance beyond a gate.
	# Reach intermediate corners first. Old replays keep their original stopping behaviour.
	var routed := (
		stop_distance > 0.0
		and goal != point
		and unit.withdrawing
		and world.morale != null
		and world.morale.wounded_routes
	)
	if water != null:
		var waypoint := water.goal(unit.pos, world.clamp_to_field(goal), unit.def.radius)
		routed = routed or waypoint != goal
		goal = waypoint
	var offset := goal - unit.pos
	var distance := offset.length()
	var stop := 0.0 if routed else stop_distance
	if distance <= stop:
		return not routed
	var slow := unit.slow_factor if unit.slow_until > world.tick else 1.0
	if world.front != null:
		if not unit.def.flyer:
			slow *= world.front.speed(unit.pos, world.bounds.size.y)
		slow *= FactionDoctrine.speed_factor(world, unit)
	var step_len := unit.def.speed * speed_factor * slow / float(SimWorld.TICK_RATE)
	var direction := offset / distance
	var travel := minf(step_len, distance - stop)
	var wanted := world.clamp_to_field(unit.pos + direction * travel)
	var moved := wanted if world.siege == null else world.siege.unit_step(unit, wanted, tunnel)
	unit.pos = moved if water == null else water.step(unit.pos, moved, unit.def.radius)
	world.grid.move(unit)
	return not routed and travel < step_len


## Pushes overlapping bodies apart. Only units that moved recently look for overlaps (a
## soldier standing in formation cannot create one), each on every other tick; a mover takes
## the whole push when the other body stands still, half when both move. The push is spread
## over two ticks (PUSH_NOW now, the rest carried to the next tick): applied whole on every
## other tick it made crowded soldiers step out and back in at 10 Hz. Pushes are computed
## first and applied after, so the result does not depend on iteration order; the bodies a
## soldier touches are taken in the order of their ids (0.17.0), not of the grid's cells, so
## the native kernel (NativeKernels, docs/CPP_MODULES.md) finds exactly the same pushes.
static func separate_bodies(world: SimWorld, pushes: Array[Vector2], query: Array[SimUnit]) -> void:
	if world.native == null or not world.native.separation_pushes(world, pushes):
		find_pushes(world, pushes, query)
	_apply_pushes(world, pushes)


## Whether [param unit] slips through the crowd, neither pushed nor pushing: refugees, and a
## hero (champion) under the player's move or retreat order, who rides through foes and friends
## alike. Ringed by foes standing in their blows, he could not get out before (playtest 0.26.0:
## "the hero is stuck and does not follow the order").
## Soldiers of a squad jammed in a friendly crowd slip through it too (CrowdSqueeze).
static func slips(world: SimWorld, unit: SimUnit) -> bool:
	if unit.def.civilian or unit.squeezing:
		return true
	if not unit.def.champion:
		return false
	var squad := world.get_squad(unit.squad_id)
	return squad != null and UnitAI.disengaging(squad)


## The GDScript reference of the separation's search (and its fallback without the library).
static func find_pushes(world: SimWorld, pushes: Array[Vector2], query: Array[SimUnit]) -> void:
	var units := world.units
	pushes.resize(units.size())
	pushes.fill(Vector2.ZERO)
	var ids := PackedInt64Array()
	var shoves := PackedVector2Array()
	for i in units.size():
		var unit := units[i]
		if not unit.is_alive() or unit.still_ticks >= SETTLED_TICKS:
			continue
		if (unit.id + world.tick) % 2 != 0:
			continue  # movers check overlaps every other tick (halves the cost; still smooth)
		if slips(world, unit):
			continue  # refugees slip through the crowd (a packed yard held them for good)
		var pos := unit.pos
		var radius := unit.def.radius
		var flies := unit.def.flyer
		var widest := radius + world.max_body_radius - OVERLAP_TOLERANCE
		var widest_sq := widest * widest
		query.clear()
		world.grid.query_radius(pos, widest, query)
		ids.clear()
		shoves.clear()
		for other in query:
			# Distance first: most bodies in the scanned cells do not touch this one (about 25
			# scanned for 3–4 touching in a melee). No body is wider than max_body_radius, so
			# beyond `widest` none can touch: that cut skips reading the other's radius.
			var offset := pos - other.pos
			var dist_sq := offset.length_squared()
			if dist_sq >= widest_sq:
				continue
			var reach := radius + other.def.radius - OVERLAP_TOLERANCE
			if dist_sq >= reach * reach:
				continue
			if other == unit or not other.is_alive() or unit.z != other.z:
				continue
			# Flying bodies share airspace, not the ground soldiers' horizontal crowd.
			if other.def.flyer != flies or slips(world, other):
				continue
			var dist := sqrt(dist_sq)
			var away := offset / dist if dist > 0.001 else Vector2(signf(unit.id - other.id), 0.0)
			var share := 1.0 if other.still_ticks >= SETTLED_TICKS else 0.5
			# Kept in the order of the bodies' ids (a handful: insertion is cheapest), so the
			# sum does not depend on the grid's order.
			var at := ids.size()
			while at > 0 and ids[at - 1] > other.id:
				at -= 1
			ids.insert(at, other.id)
			shoves.insert(at, away * (reach - dist) * share)
		for index in mini(shoves.size(), MAX_PUSHES_PER_UNIT):
			pushes[i] += shoves[index]


static func _apply_pushes(world: SimWorld, pushes: Array[Vector2]) -> void:
	var units := world.units
	for i in units.size():
		var unit := units[i]
		# Spread over PUSH_TICKS ticks: found every other tick, each push overlaps the next.
		var share := pushes[i] / float(PUSH_TICKS)
		var push := share + unit.push_carry
		unit.push_carry = unit.push_later + share
		unit.push_later = unit.push_last + share
		unit.push_last = share
		unit.shoved = push
		if push != Vector2.ZERO:
			var wanted := world.clamp_to_field(unit.pos + push)
			var tunnel := unit.def.burrower and world.get_squad(unit.squad_id).tunnel_open
			var moved := (
				wanted if world.siege == null else world.siege.unit_step(unit, wanted, tunnel)
			)
			if world.water != null and not unit.def.flyer and unit.z <= 0.0:
				moved = world.water.step(unit.pos, moved, unit.def.radius)
			if moved != unit.pos and unit.still_ticks > 0:
				_unsettle(world, unit)  # only standing soldiers can belong to a dozing squad
			unit.pos = moved
			world.grid.move(unit)


## A shoved soldier of a dozing squad must step back into his slot at full pace
## (SquadCadence): his squad is updated whole on the next pass.
static func _unsettle(world: SimWorld, unit: SimUnit) -> void:
	var squad := world.get_squad(unit.squad_id)
	if squad != null:
		squad.settled = false


## Updates velocity and the run/still counters from this tick's real displacement.
static func update_motion_counters(world: SimWorld) -> void:
	for unit in world.units:
		var moved := unit.pos - unit.prev_pos
		unit.velocity = moved * float(SimWorld.TICK_RATE)
		var full_step := unit.def.speed / float(SimWorld.TICK_RATE)
		var distance_sq := moved.length_squared()
		var still := full_step * STILL_THRESHOLD
		var run := full_step * RUN_THRESHOLD
		var moving := distance_sq >= still * still
		if moving:
			unit.still_ticks = 0
		if unit.is_engaged():
			unit.run_ticks = 0  # locked in melee: no room to build a charge
		elif distance_sq >= run * run:
			unit.run_ticks = mini(unit.run_ticks + 1, SimWorld.TICK_RATE * 10)
		else:
			unit.run_ticks = maxi(0, unit.run_ticks - RUN_DECAY_PER_STILL_TICK)
		if not moving:
			unit.still_ticks = mini(unit.still_ticks + 1, SimWorld.TICK_RATE * 10)
