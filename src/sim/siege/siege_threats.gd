class_name SiegeThreats
extends RefCounted
## Local alternatives based on observed danger, not new movement kernels.

## The local fallback evaluates stopped infantry only, not every attacking soldier.
const FOOT_STALL: int = SimWorld.TICK_RATE * 6
const CAMP_REACH: float = 220.0


## A stationary squad with nobody striking and no engine to follow may switch lanes. Stagger
## the checks by id, so a congested rank does not turn as one and block the new lane again.
static func recover_foot_lane(world: SimWorld, squad: SimSquad) -> SiegeSegment:
	var siege := world.siege
	var wall := siege.fortress
	var here := wall.section_at(squad.anchor.y)
	var held := squad.siege_detour_lane
	if held >= 0 and world.tick < squad.siege_detour_until:
		return wall.segments[held]
	squad.siege_detour_lane = -1
	if (world.tick + squad.id) % SimWorld.TICK_RATE != 0:
		return here
	if squad.members.any(
		func(unit: SimUnit) -> bool:
			return (
				unit.is_alive()
				and (unit.still_ticks < FOOT_STALL or unit.state == SimUnit.State.ATTACKING)
			)
	):
		return here
	var best := here
	var best_cost := siege.danger.along(squad.anchor, wall.face(here, 1, 25.0)) + 3
	for index: int in [here.index - 1, here.index + 1]:
		if index < 0 or index >= wall.segments.size():
			continue
		var candidate := wall.segments[index]
		var trail := siege.danger.along(squad.anchor, wall.face(candidate, 1, 25.0))
		if trail < best_cost:
			best = candidate
			best_cost = trail
	if best != here:
		squad.siege_detour_lane = best.index
		squad.siege_detour_until = world.tick + FOOT_STALL
	return best


static func camp_guard(world: SimWorld, squad: SimSquad, machine: SiegeMachine) -> SimSquad:
	var best: SimSquad
	var limit := minf(squad.def.sight_range, CAMP_REACH)
	var distance := limit * limit
	var wall := world.siege.fortress
	for enemy in world.opposing_squads(squad.team):
		if not enemy.is_alive() or enemy.routed or enemy.wall_section >= 0:
			continue
		if enemy.anchor.distance_squared_to(machine.pos) > CAMP_REACH * CAMP_REACH:
			continue
		if wall.blocks_line(squad.anchor, enemy.anchor, 0.0):
			continue
		var d := enemy.anchor.distance_squared_to(squad.anchor)
		if d < distance or (d == distance and best != null and enemy.id < best.id):
			best = enemy
			distance = d
	return best


## Riders charging a camp fight the garrison before coming back to the tents.
static func intercept_camp_guard(world: SimWorld, squad: SimSquad, camp: SiegeMachine) -> bool:
	if camp.profile.mode != &"camp" or not squad.def.has_tag(&"cavalry"):
		return false
	var guard := camp_guard(world, squad, camp)
	if guard == null:
		return false
	squad.target_squad_id = guard.id
	SquadAI._fight(world, squad, guard, SimSquad.Stance.AGGRESSIVE)
	return true
