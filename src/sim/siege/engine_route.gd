class_name EngineRoute
extends RefCounted
## A siege engine rolling towards the keep's wall meets the player's field works (0.18.0, a
## playtest: the ram rolled straight through the player's walls). It goes round them like a
## squad (FieldWorks.detour) and never into them (FieldWorks.step); walled in, it stops and
## batters the work in its way until it falls.

## Half the width of an engine on the ground (px): how close it comes to a work.
const RADIUS: float = 18.0
## A work this close to the engine's body is in its way (px).
const CONTACT: float = 12.0
## A waypoint this close counts as reached (px).
const REACHED: float = 6.0
## Damage of one blow at a field work: the engine's own damage, at least this much.
const MIN_BLOW: int = 40


## Moves [param engine] up to [param travel] px towards [param goal] round the field works.
## False when it is walled in and batters a work instead of moving.
static func roll(
	world: SimWorld, siege: SiegeBattle, engine: SiegeMachine, goal: Vector2, travel: float
) -> bool:
	var works := siege.works
	if engine.waypoint.is_finite() and engine.pos.distance_to(engine.waypoint) <= REACHED:
		engine.waypoint = Vector2.INF
	var way := engine.waypoint
	if not way.is_finite():
		way = works.detour(engine.pos, goal, RADIUS, siege.danger)
		if way.is_equal_approx(engine.pos):
			way = goal  # walled in: straight at the works, to batter them
		elif not way.is_equal_approx(goal):
			engine.waypoint = way
	var before := engine.pos
	engine.pos = works.step(before, before.move_toward(way, travel), RADIUS)
	if engine.pos.distance_squared_to(before) < 0.0001 and not before.is_equal_approx(goal):
		engine.waypoint = Vector2.INF
		batter(world, siege, engine)
		return false
	return true


## [param machine] is a ram on its way to the keep with the player's field works across it
## (its foot shields it and waits for the breach: SiegeOrders._await_entry).
static func breaking_works(siege: SiegeBattle, machine: SiegeMachine) -> bool:
	if machine.state != SiegeMachine.State.APPROACH or machine.profile.mode != &"ram":
		return false
	if siege.works.walls.is_empty():
		return false
	var goal := Vector2(siege.fortress.x, machine.pos.y)
	return siege.works.blocks(machine.pos, goal, RADIUS)


## Where the foot of [param squad] stands while [param machine] breaks the player's works
## (breaking_works): just ahead of it, between it and the works' shooters, [param shift] px
## aside, and no further until the way is open (0.19.0, a playtest: waves filed into the
## killing ground instead).
static func shield_spot(
	siege: SiegeBattle, machine: SiegeMachine, squad: SimSquad, shift: float
) -> Vector2:
	var spot := machine.pos + Vector2(-SiegeOrders.ESCORT_GAP - squad.def.radius, shift)
	return siege.works.step(machine.pos, spot, squad.def.radius)


## [param engine] strikes the field wall or tower against it, once per its period.
static func batter(world: SimWorld, siege: SiegeBattle, engine: SiegeMachine) -> void:
	if world.tick < engine.ready_at:
		return
	engine.ready_at = world.tick + maxi(1, engine.profile.period)
	engine.moved_at = world.tick  # battering is progress: the infantry keeps waiting for it
	var works := siege.works
	var blow := maxi(MIN_BLOW, engine.profile.damage)
	for wall in works.walls:
		if works.wall_rect(wall).grow(RADIUS + CONTACT).has_point(engine.pos):
			works.damage_wall(world, wall, blow)
			return
	for tower in works.towers:
		if tower.hp > 0 and works.tower_rect(tower).grow(RADIUS + CONTACT).has_point(engine.pos):
			if works.damage_tower(tower, blow):
				siege.message("A field tower fell")
			return
