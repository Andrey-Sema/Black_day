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
