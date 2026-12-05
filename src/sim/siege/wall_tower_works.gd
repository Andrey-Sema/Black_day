class_name WallTowerWorks
extends RefCounted
## Fixed bastions placed in the rampart itself, without sharing an occupied wall walk.


## Ordinary platforms at the ends keep their art margin without rejecting the whole module.
## Built-in bastions still use the exact architectural centre through default_site().
static func platform_site(wall: SiegeFortress, section: int) -> int:
	var field := wall.bounds
	return clampi(
		SiegeBattle.default_site(wall.segments[section]),
		ceili(field.position.y) + SiegeBattle.TOWER_MARGIN,
		floori(field.end.y) - SiegeBattle.TOWER_MARGIN
	)


static func allows(catalog: SiegeCatalog, kind: StringName) -> bool:
	return catalog.towers.has(kind) and kind not in [&"catapult", &"ballista"]


static func blocker(
	siege: SiegeBattle, index: int, kind: StringName, world: SimWorld = null
) -> String:
	if not allows(siege.catalog, kind):
		return "This tower cannot be built into the wall."
	if index < 0 or index >= siege.fortress.segments.size():
		return "Choose a wall section."
	var section := siege.fortress.segments[index]
	if section.gate or section.hp != section.max_hp or section.captured:
		return "A wall tower needs an intact section without a gate."
	if world != null and _occupied(world, index):
		return "Move the defenders off this wall section first."
	var site := SiegeBattle.default_site(section)
	return siege.tower_blocker(site)


static func _occupied(world: SimWorld, index: int) -> bool:
	for squad in world.squads:
		if not squad.is_alive():
			continue
		if squad.occupies_wall(index) or squad.wall_walk_path.has(index):
			return true
		var task: SiegeTask = world.siege.tasks.get(squad.id)
		if task != null and task.operation == SiegeCommand.Action.MOUNT and task.target == index:
			return true
	return false


static func build(siege: SiegeBattle, index: int, kind: StringName) -> bool:
	var section := siege.fortress.segments[index]
	var site := SiegeBattle.default_site(section)
	siege.build_tower(index, kind, site)
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null or tower.hp <= 0:
		return false
	var bonus := install(siege, section, kind)
	section.hp += bonus
	return true


static func install(siege: SiegeBattle, section: SiegeSegment, kind: StringName) -> int:
	section.tower_profile = kind
	var bonus := siege.catalog.towers[kind].hp
	section.max_hp += bonus
	return bonus


static func clear_for(siege: SiegeBattle, tower: SiegeTower) -> void:
	if tower.on_field() or tower.hp > 0:
		return
	var section := siege.fortress.segments[tower.section]
	if tower.site == SiegeBattle.default_site(section):
		clear(siege, section)


static func clear(siege: SiegeBattle, section: SiegeSegment) -> void:
	if section.tower_profile == &"":
		return
	section.max_hp -= siege.catalog.towers[section.tower_profile].hp
	section.hp = mini(section.hp, section.max_hp)
	section.tower_profile = &""


## Climbing engines go to a neighbouring regular wall instead of piling up under a bastion.
static func retarget_access(
	world: SimWorld, siege: SiegeBattle, engine: SiegeMachine, old: SiegeSegment
) -> SiegeSegment:
	var nearest: SiegeSegment
	var best := INF
	for section in siege.fortress.segments:
		var distance := absf(section.center() - old.center())
		if section.hp > 0 and not section.gate and section.tower_profile == &"" and distance < best:
			nearest = section
			best = distance
	var crew := world.get_squad(engine.bearers)
	if nearest == null:
		if crew != null:
			crew.carried_engine = -1
		engine.state = SiegeMachine.State.SPENT
		return null
	engine.target_section = nearest.index
	engine.state = SiegeMachine.State.APPROACH
	engine.waypoint = Vector2.INF
	if crew != null and crew.is_alive():
		crew.carried_engine = engine.id
		crew.assault_lane = nearest.index
	return nearest
