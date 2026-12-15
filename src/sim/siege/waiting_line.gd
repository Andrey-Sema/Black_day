class_name WaitingLine
extends RefCounted
## Where attacker squads with no way in yet stand (SiegeOrders): in a line behind the waiting
## squads on their lane, or side by side along the wall they hack at.

## A squad that finds its waiting spot taken lines up this far behind the squad there (px).
const WAIT_GAP: float = 48.0
## Most squads one waiting line holds before a newcomer stands in the last one (0.17.0: bigger
## squads thin out more slowly at the wall, and a dozen or more wait on one lane at once).
const WAIT_LINE: int = 24
## Spots along the wall a storming squad tries, alternating sides (along_wall).
const WALL_SLOTS: int = 9


## A spot at the wall for [param squad] beside the squads already hacking at it, as near
## [param wait] as there is room; behind them only when the wall is full. Squads storming the
## wall used to queue in one column on their lane, up to a field's width long, and only the
## head of it fought (a player's report, 0.18.0).
static func along_wall(
	world: SimWorld, squad: SimSquad, wait: Vector2, outward: float = 1.0
) -> Vector2:
	if world.siege_squads != null:
		var proposed := world.siege_squads.waiting(world, squad, wait, outward, true)
		if proposed.is_finite():
			return proposed
	var bounds := world.siege.fortress.bounds
	var step := squad.width() + WAIT_GAP
	var margin := squad.width() * 0.5
	for k in WALL_SLOTS:
		var side := float((k + 1) / 2) * (1.0 if k % 2 == 1 else -1.0)
		var spot := wait + Vector2(0.0, side * step)
		if spot.y - margin < bounds.position.y or spot.y + margin > bounds.end.y:
			continue
		if _waiting_at(world, squad, spot, wait, outward) == null:
			return spot
	return behind(world, squad, wait, outward)


## Squads waiting on one lane used to be given one spot: the later squad stood inside the
## first, whose settled soldiers shoved it out at several times walking pace every few ticks,
## and its men danced back and forth for as long as they waited. A squad now lines up behind
## every friendly squad holding where it would stand that is nearer the spot than it is (so the
## squads keep their order in the line and never swap places).
static func behind(
	world: SimWorld, squad: SimSquad, wait: Vector2, outward: float = 1.0
) -> Vector2:
	if world.siege_squads != null:
		var proposed := world.siege_squads.waiting(world, squad, wait, outward, false)
		if proposed.is_finite():
			return proposed
	var spot := wait
	for attempt in WAIT_LINE:
		var blocker := _waiting_at(world, squad, spot, wait, outward)
		if blocker == null:
			break
		spot.x = (
			blocker.anchor.x
			+ blocker.back_extent() * outward
			+ squad.def.radius * outward
			+ WAIT_GAP * outward
		)
	return spot


## A friendly squad holding on the ground, nearer [param wait] than [param squad], whose ranks
## would overlap [param squad] at [param spot] (both face the wall, to the left: their ranks
## reach back to the right of the anchor).
static func _waiting_at(
	world: SimWorld, squad: SimSquad, spot: Vector2, wait: Vector2, outward: float
) -> SimSquad:
	# Nearness along the line (across the field), not straight to the spot: squads side by
	# side at different heights each measured their own way and each thought itself first, so
	# three wide squads could stand in one another for good (0.17.0).
	var mine := absf(squad.anchor.x - wait.x)
	var width := squad.width()
	var front_edge := spot.x * outward - squad.def.radius
	var back_edge := spot.x * outward + squad.back_extent()
	for other in world.allied_squads(squad.team):
		if (
			other == squad
			or other.team != squad.team
			or other.mode != SimSquad.Mode.HOLD
			or other.routed
			or other.wall_section >= 0
			or not other.is_alive()
		):
			continue
		var theirs := absf(other.anchor.x - wait.x)
		if theirs > mine or (theirs == mine and other.id > squad.id):
			continue
		if absf(other.anchor.y - spot.y) * 2.0 >= other.width() + width:
			continue
		var front := maxf(front_edge, other.anchor.x * outward - other.def.radius - WAIT_GAP * 0.5)
		var back := minf(back_edge, other.anchor.x * outward + other.back_extent() + WAIT_GAP * 0.5)
		if front < back:
			return other
	return null


## Another squad of [param squad]'s side is going up [param machine] right now.
static func climbing(
	world: SimWorld, squad: SimSquad, machine: SiegeMachine, entry: Vector2, outward: Vector2
) -> bool:
	for other in world.allied_squads(squad.team):
		if (
			other != squad
			and other.climb_machine == machine.id
			and other.wall_section < 0
			and not other.routed
			and other.is_alive()
		):
			var own_entry := entry + outward * (other.def.radius - squad.def.radius)
			if other.anchor.distance_squared_to(own_entry) <= SiegeBattle.MOUNT_DISTANCE ** 2:
				return true
	return false
