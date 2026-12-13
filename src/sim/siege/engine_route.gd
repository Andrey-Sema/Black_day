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
## The foot waiting for an engine stands this far beyond the towers' reach (px), and never
## further than MAX_HOLD px from the keep's wall.
const OUT_OF_REACH_MARGIN: float = 30.0
const MAX_HOLD: float = 1000.0
## Step (px) of the search for the edge of a sector tower's field of fire.
const SECTOR_PROBE: float = 16.0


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


## Where the foot of [param squad] waits for [param machine] on its way to the keep: out of
## the reach of the towers over its lane while the engine is still behind ([param line_x] at
## the nearest), then just ahead of it as it rolls in, between it and the shooters, and at the
## face of the player's works while it breaks them ([param shift] px aside). 0.19.0, a
## playtest: the foot stood in the towers' fire waiting for engines, or filed into the
## killing ground ahead of them.
static func shield_spot(
	siege: SiegeBattle, machine: SiegeMachine, squad: SimSquad, shift: float, line_x: float
) -> Vector2:
	var ahead := machine.pos + Vector2(-SiegeOrders.ESCORT_GAP - squad.def.radius, shift)
	var spot := Vector2(minf(ahead.x, out_of_reach(siege, ahead.y, line_x)), ahead.y)
	return siege.works.step(machine.pos, spot, squad.def.radius)


## The nearest x before the keep at height [param y] that no standing tower (on the wall or
## the field) reaches, OUT_OF_REACH_MARGIN px clear; never nearer than [param line_x], never
## further than MAX_HOLD px from the wall.
static func out_of_reach(siege: SiegeBattle, y: float, line_x: float) -> float:
	var x := line_x
	for tower in EngineAim.towers(siege):
		if tower.profile.damage <= 0:
			continue
		var reach := TowerLines.reach(siege, tower) + OUT_OF_REACH_MARGIN
		var point := tower.point(siege.fortress)
		var rise := absf(point.y - y)
		if rise < reach:
			x = maxf(x, _reach_end(tower, point, y, sqrt(reach * reach - rise * rise)))
	return minf(x, siege.fortress.x + MAX_HOLD)


## The furthest x at height [param y] that [param tower] at [param point] still hits, its circle
## being [param half] px either side there: the circle's edge for a tower that shoots all round;
## for a sector tower the last spot inside its sector (0.21.0: the foot waits in its blind
## zone), or -INF when the sector misses the line.
static func _reach_end(tower: SiegeTower, point: Vector2, y: float, half: float) -> float:
	if not tower.sector():
		return point.x + half
	var x := point.x + half
	while x >= point.x - half:
		if tower.covers(point, Vector2(x, y)):
			return x + OUT_OF_REACH_MARGIN * 0.5
		x -= SECTOR_PROBE
	return -INF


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

	for tower in works.ring_towers:
		if (
			tower.hp > 0
			and not tower.ring_masked
			and works.tower_rect(tower).grow(RADIUS + CONTACT).has_point(engine.pos)
		):
			if works.damage_tower(tower, blow):
				siege.message(FieldWorks.tower_fall(tower))
			return
