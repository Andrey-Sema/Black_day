class_name SiegeThreats
extends RefCounted
## Local alternatives based on observed danger, not new movement kernels.

## The local fallback evaluates stopped infantry only, not every attacking soldier.
const FOOT_STALL: int = SimWorld.TICK_RATE * 6
const CAMP_REACH: float = 220.0
## Spread after repeated ranged hits without waiting for the first casualties.
const FOOT_FIRE_PRESSURE: int = 7
## Do not wheel the formation for a trivial difference in walking cost.
const FOOT_TURN_COST: float = 3.0 * DangerMap.POINT_COST
## Evaluate at most two neighboring sections per side, even on the large modular castle.
const FOOT_LATERAL_SECTIONS: int = 2


## A stationary squad with nobody striking and no engine to follow may switch lanes. Stagger
## the checks by id, so a congested rank does not turn as one and block the new lane again.
static func recover_foot_lane(world: SimWorld, squad: SimSquad) -> SiegeSegment:
	var siege := world.siege
	var wall := siege.fortress
	var here := wall.section_at(squad.anchor.y)
	var held := squad.siege_detour_lane
	if (
		held >= 0
		and world.tick < squad.siege_detour_until
		and not wall.segments[held].passable()
		and not wall.segments[held].captured
	):
		return wall.segments[held]
	squad.siege_detour_lane = -1
	if (world.tick + squad.id) % SimWorld.TICK_RATE != 0:
		return here
	var approach := wall.face(here, 1, squad.def.radius + 2.0)
	var taking_fire := siege.danger.fire_along(squad.anchor, approach) >= FOOT_FIRE_PRESSURE
	if squad.members.any(
		func(unit: SimUnit) -> bool:
			return (
				unit.is_alive()
				and (
					unit.state == SimUnit.State.ATTACKING
					or (not taking_fire and unit.still_ticks < FOOT_STALL)
				)
			)
	):
		return here
	var best := here
	var best_cost := _approach_cost(siege, squad, here) + FOOT_TURN_COST
	for offset in range(-FOOT_LATERAL_SECTIONS, FOOT_LATERAL_SECTIONS + 1):
		var index := here.index + offset
		if offset == 0 or index < 0 or index >= wall.segments.size():
			continue
		var candidate := wall.segments[index]
		if candidate.captured or candidate.passable():
			continue
		var cost := _approach_cost(siege, squad, candidate)
		if cost < best_cost:
			best = candidate
			best_cost = cost
	if best != here:
		squad.siege_detour_lane = best.index
		squad.siege_detour_until = world.tick + FOOT_STALL
	return best


static func _approach_cost(siege: SiegeBattle, squad: SimSquad, section: SiegeSegment) -> float:
	var point := siege.fortress.face(section, 1, squad.def.radius + 2.0)
	var trail := siege.danger.observed_along(squad.anchor, point)
	return squad.anchor.distance_to(point) + trail * DangerMap.POINT_COST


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


static func can_attack_engine(squad: SimSquad) -> bool:
	for member: SimUnit in squad.members:
		if member.is_alive() and not member.withdrawing:
			return true
	return false


static func warn_no_engine_attack(siege: SiegeBattle, squad: SimSquad) -> void:
	siege.message(
		(
			"The General is wounded and cannot attack"
			if squad.def.id == &"captain"
			else "No fit soldiers in the squad to attack the engine"
		)
	)


static func eligible_defender(squad: SimSquad, operation: SiegeCommand.Action) -> bool:
	if squad.team != 0 or squad.routed:
		return false
	if operation == SiegeCommand.Action.REPAIR or operation == SiegeCommand.Action.COUNTERMINE:
		return squad.def.has_tag(&"sapper")
	if operation == SiegeCommand.Action.MOUNT or operation == SiegeCommand.Action.PUSH:
		return not squad.def.has_tag(&"cavalry")
	return true
