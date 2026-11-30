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
## Share of a separation push applied on the tick it is found; the rest follows a tick later.
const PUSH_NOW: float = 0.5


## Moves [param unit] one tick towards [param point]; true when within [param stop_distance].
static func move_towards(
	world: SimWorld, unit: SimUnit, point: Vector2, stop_distance: float, speed_factor: float
) -> bool:
	var tunnel := unit.def.burrower and world.get_squad(unit.squad_id).tunnel_open
	var goal := point if world.siege == null else world.siege.unit_goal(unit, point, tunnel)
	var offset := goal - unit.pos
	var distance := offset.length()
	if distance <= stop_distance:
		return true
	var slow := unit.slow_factor if unit.slow_until > world.tick else 1.0
	if world.front != null:
		if not unit.def.flyer:
			slow *= world.front.speed(unit.pos, world.bounds.size.y)
		slow *= FactionDoctrine.speed_factor(world, unit)
	var step_len := unit.def.speed * speed_factor * slow / float(SimWorld.TICK_RATE)
	var direction := offset / distance
	var travel := minf(step_len, distance - stop_distance)
	var wanted := world.clamp_to_field(unit.pos + direction * travel)
	unit.pos = wanted if world.siege == null else world.siege.unit_step(unit, wanted, tunnel)
	world.grid.move(unit)
	return travel < step_len


## Pushes overlapping bodies apart. Only units that moved recently look for overlaps (a
## soldier standing in formation cannot create one), each on every other tick; a mover takes
## the whole push when the other body stands still, half when both move. The push is spread
## over two ticks (PUSH_NOW now, the rest carried to the next tick): applied whole on every
## other tick it made crowded soldiers step out and back in at 10 Hz. Pushes are computed
## first and applied after, so the result does not depend on iteration order.
static func separate_bodies(world: SimWorld, pushes: Array[Vector2], query: Array[SimUnit]) -> void:
	var units := world.units
	pushes.resize(units.size())
	pushes.fill(Vector2.ZERO)
	for i in units.size():
		var unit := units[i]
		if not unit.is_alive() or unit.still_ticks >= SETTLED_TICKS:
			continue
		if (unit.id + world.tick) % 2 != 0:
			continue  # movers check overlaps every other tick (halves the cost; still smooth)
		var pos := unit.pos
		var radius := unit.def.radius
		var widest := radius + world.max_body_radius - OVERLAP_TOLERANCE
		var widest_sq := widest * widest
		query.clear()
		world.grid.query_radius(pos, widest, query)
		var pushes_done := 0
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
			var dist := sqrt(dist_sq)
			var away := offset / dist if dist > 0.001 else Vector2(signf(unit.id - other.id), 0.0)
			var share := 1.0 if other.still_ticks >= SETTLED_TICKS else 0.5
			pushes[i] += away * (reach - dist) * share
			pushes_done += 1
			if pushes_done >= MAX_PUSHES_PER_UNIT:
				break
	for i in units.size():
		var unit := units[i]
		var push := pushes[i] * PUSH_NOW + unit.push_carry
		unit.push_carry = pushes[i] * (1.0 - PUSH_NOW)
		unit.shoved = push
		if push != Vector2.ZERO:
			var wanted := world.clamp_to_field(unit.pos + push)
			var tunnel := unit.def.burrower and world.get_squad(unit.squad_id).tunnel_open
			unit.pos = (
				wanted if world.siege == null else world.siege.unit_step(unit, wanted, tunnel)
			)
			world.grid.move(unit)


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
