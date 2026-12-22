class_name EngineAim
extends RefCounted
## Enemy stone- and bolt-throwers (catapult, trebuchet, ballista, bombard) hunt the defenders'
## towers before the wall. An engine keeps shooting the tower it chose while it stands and is
## in reach (engine reach times siege rule engine_aim_reach), else picks a new one: a tower
## that can hit it back first, then damaged towers (finish them), support towers last.
## On the way in it halts as soon as a tower is within its own reach (towers built out on the
## field); with no tower in reach it moves to the nearest one's section (at most
## engine_aim_moves times), and shoots the wall only when no tower is left to reach.

const MODES: Array[StringName] = [&"lob", &"bolt", &"ball"]
## Choice weights (px of distance): a tower that reaches the engine, a full-health tower
## (scaled by its health share), a tower that deals no damage (watch, infirmary).
const THREAT_PULL: float = 260.0
const HEALTH_PUSH: float = 300.0
const SUPPORT_PUSH: float = 160.0


static func shoots(engine: SiegeMachine) -> bool:
	return engine.profile.mode in MODES


## The tower standing at [param site] (negative sites are towers on the field), or null.
static func tower_at(siege: SiegeBattle, site: int) -> SiegeTower:
	if site == SiegeMachine.NO_AIM:
		return null
	if site <= RingTurrets.FIRST_SITE and siege.ring_turrets != null:
		return siege.ring_turrets.by_site(site)
	if site < 0:
		for tower in siege.works.towers:
			if tower.site == site:
				return tower
		return null
	return siege.towers.get(site)


## A tower still up: alive, and on a held wall section or out on the field.
static func standing(siege: SiegeBattle, tower: SiegeTower) -> bool:
	if tower == null or tower.hp <= 0 or tower.ring_masked:
		return false
	return tower.on_field() or not siege.fortress.segment(tower.section).captured


## Original turrets can be attacked, but do not count as player-built weapons when the
## director allocates a wave's counter-battery or chooses its screening formation.
static func towers(siege: SiegeBattle, include_ring: bool = true) -> Array[SiegeTower]:
	var result: Array[SiegeTower] = []
	for tower: SiegeTower in siege.towers.values():
		if standing(siege, tower):
			result.append(tower)
	for tower in siege.works.towers:
		if standing(siege, tower):
			result.append(tower)
	if include_ring:
		for tower in siege.works.ring_towers:
			if standing(siege, tower):
				result.append(tower)
	return result


static func aim_reach(siege: SiegeBattle, engine: SiegeMachine) -> float:
	return engine.profile.reach * siege.catalog.number("engine_aim_reach")


## The tower [param engine] shoots now (remembered in its aim_site), or null for none in reach.
static func choose(siege: SiegeBattle, engine: SiegeMachine) -> SiegeTower:
	var reach := aim_reach(siege, engine)
	var current := tower_at(siege, engine.aim_site)
	if (
		standing(siege, current)
		and _same_front(siege.fortress, engine, current)
		and _distance(siege, engine, current) <= reach
	):
		return current
	var best: SiegeTower
	var best_score := INF
	for tower in towers(siege):
		if not _same_front(siege.fortress, engine, tower):
			continue
		var distance := _distance(siege, engine, tower)
		if distance > reach:
			continue
		var score := _score(siege, tower, distance, engine.pos)
		if score < best_score:
			best_score = score
			best = tower
	engine.aim_site = best.site if best != null else SiegeMachine.NO_AIM
	return best


## True when a tower stands within [param engine]'s own reach: it stops there to shoot.
static func halts(siege: SiegeBattle, engine: SiegeMachine) -> bool:
	if not shoots(engine):
		return false
	for tower in towers(siege):
		if (
			_same_front(siege.fortress, engine, tower)
			and _distance(siege, engine, tower) <= engine.profile.reach
		):
			return true
	return false


## With no tower in reach: heads for the nearest tower's section (true), or back to its
## firing point in front of its section when it halted elsewhere (true), or stays (false).
static func relocate(siege: SiegeBattle, engine: SiegeMachine) -> bool:
	var wall := siege.fortress
	if engine.aim_moves < roundi(siege.catalog.number("engine_aim_moves")):
		var nearest: SiegeTower
		var gap := INF
		for tower in towers(siege):
			if not _same_front(wall, engine, tower):
				continue
			var distance := _distance(siege, engine, tower)
			if distance < gap:
				gap = distance
				nearest = tower
		if nearest != null:
			var lane := nearest.section
			if nearest.on_field():
				lane = _field_lane(wall, engine, nearest.ground.y).index
			if lane != engine.target_section and wall.segment(lane).hp > 0:
				engine.target_section = lane
				engine.aim_moves += 1
				engine.state = SiegeMachine.State.APPROACH
				return true
	var stand := WestAssault.engine_goal(siege, engine, wall.segment(engine.target_section))
	if engine.pos.distance_to(stand) > 4.0:
		engine.state = SiegeMachine.State.APPROACH
		return true
	return false


static func _field_lane(wall: SiegeFortress, engine: SiegeMachine, y: float) -> SiegeSegment:
	if wall.west_section(engine.target_section):
		return wall.ring.rear_section_at(y)
	return wall.section_at(y)


static func _same_front(wall: SiegeFortress, engine: SiegeMachine, tower: SiegeTower) -> bool:
	if not wall.west_field:
		return true
	var west := wall.west_section(engine.target_section)
	var tower_west := wall.west_section(tower.section)
	if tower.ring_turret:
		tower_west = tower.facing().x < 0.0
	elif tower.on_field():
		tower_west = tower.ground.x < wall.ring.rear_x
	return west == tower_west


## An engine's shot lands on [param tower]: no repairs for engine_hit_repair_lock seconds.
static func strike(world: SimWorld, siege: SiegeBattle, tower: SiegeTower, damage: int) -> void:
	var lock := siege.catalog.number("engine_hit_repair_lock") * SimWorld.TICK_RATE
	tower.struck_until = world.tick + roundi(lock)
	if tower.on_field():
		if siege.works.damage_tower(tower, damage):
			siege.message(FieldWorks.tower_fall(tower))
		return
	tower.hp = maxi(0, tower.hp - damage)
	if tower.hp == 0:
		WallTowerWorks.clear_for(siege, tower)
		RingTurrets.refresh_overlap(siege)
		siege.message("A tower fell: %s", [WallNames.of(siege.fortress, tower.section)])


static func _distance(siege: SiegeBattle, engine: SiegeMachine, tower: SiegeTower) -> float:
	return engine.pos.distance_to(tower.point(siege.fortress))


static func _score(siege: SiegeBattle, tower: SiegeTower, distance: float, from: Vector2) -> float:
	var catalog := siege.catalog
	var share := float(tower.hp) / float(maxi(1, tower.max_hp(catalog)))
	var score := distance + share * HEALTH_PUSH
	if tower.profile.damage <= 0:
		score += SUPPORT_PUSH
	elif (
		TowerLines.reach(siege, tower) >= distance
		and tower.covers(tower.point(siege.fortress), from)
	):
		score -= THREAT_PULL  # a sector tower facing away cannot hit back (0.21.0)
	return score


## The standing wall section facing [param machine] (the one it works on once there), or
## null when that section is breached or held by the enemy.
static func wall_post(siege: SiegeBattle, machine: SiegeMachine) -> SiegeSegment:
	var wall := siege.fortress
	var section := _field_lane(wall, machine, machine.pos.y)
	if machine.state != SiegeMachine.State.APPROACH:
		section = wall.segment(machine.target_section)
	if section.hp == 0 or section.captured:
		return null
	return section
