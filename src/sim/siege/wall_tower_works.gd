class_name WallTowerWorks
extends RefCounted
## Fixed bastions placed in the rampart itself, without sharing an occupied wall walk.


## Ordinary platforms at the ends keep their art margin without rejecting the whole module.
## Built-in bastions still use the exact architectural centre through default_site().
static func platform_site(wall: SiegeFortress, section: int) -> int:
	var place := wall.segment(section)
	if place == null or (section >= wall.segments.size() and not wall.west_section(section)):
		return -1
	var field := wall.bounds
	var along := clampi(
		SiegeBattle.default_site(place),
		ceili(field.position.y) + SiegeBattle.TOWER_MARGIN,
		floori(field.end.y) - SiegeBattle.TOWER_MARGIN
	)
	return site_for(wall, place, along)


static func site_for(wall: SiegeFortress, section: SiegeSegment, along: int) -> int:
	return along + SiegeBattle.WEST_TOWER_SITE_BASE if wall.west_section(section.index) else along


static func section_for(wall: SiegeFortress, site: int) -> SiegeSegment:
	if site < 0:
		return null
	if site >= SiegeBattle.WEST_TOWER_SITE_BASE:
		if not wall.west_field:
			return null
		return wall.ring.rear_section_at(float(SiegeBattle.wall_site_along(site)))
	return wall.section_at(float(site))


## What the player may build into a wall (siege.json, "in_wall"). A bastion that already stands
## in a saved castle stays whatever its kind.
static func allows(catalog: SiegeCatalog, kind: StringName) -> bool:
	return catalog.towers.has(kind) and catalog.towers[kind].in_wall


static func blocker(
	siege: SiegeBattle, index: int, kind: StringName, world: SimWorld = null
) -> String:
	if not siege.catalog.can_build_tower(kind) or not allows(siege.catalog, kind):
		return "This tower stands only on the ground."
	var wall := siege.fortress
	var section := wall.segment(index)
	if section == null or (index >= wall.segments.size() and not wall.west_section(index)):
		return "Choose a wall section."
	if section.gate or section.hp != section.max_hp or section.captured:
		return "A wall tower needs an intact section without a gate."
	if world != null and _occupied(world, index):
		return "Move the defenders off this wall section first."
	var site := WallTowerWorks.site_for(siege.fortress, section, SiegeBattle.default_site(section))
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
	var section := siege.fortress.segment(index)
	if section == null:
		return false
	var site := WallTowerWorks.site_for(siege.fortress, section, SiegeBattle.default_site(section))
	siege.build_tower(index, kind, site)
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null or tower.hp <= 0:
		return false
	tower.in_wall = true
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
	var section := siege.fortress.segment(tower.section)
	if (
		tower.site
		== WallTowerWorks.site_for(siege.fortress, section, SiegeBattle.default_site(section))
	):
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
	var wall := siege.fortress
	var lanes := wall.ring.rear_sections() if wall.west_section(old.index) else wall.segments
	for section in lanes:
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
