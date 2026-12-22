class_name CampaignWallTower
extends RefCounted
## Campaign preparation and persistence of a bastion integrated in the masonry.


## Reserves a replacement bastion on an unoccupied, intact wall; charges only after placement.
static func buy(
	state: CampaignState, siege: SiegeBattle, section: int, profile: StringName
) -> String:
	if CampaignDeployment.protected_postern(
		siege.fortress, state.building_count("castle"), section
	):
		return "The north postern is reserved for reinforcements."
	var refusal := WallTowerWorks.blocker(siege, section, profile)
	if not refusal.is_empty():
		return refusal
	if state.has_trial(CampaignState.Trial.BARE_WALLS):
		return "Challenge: no new towers or upgrades."
	var limit := state.event_rules.hard_tower_limit
	if CampaignEvents.hard(state) and siege.towers.size() + siege.works.towers.size() >= limit:
		return "Hard: at most %d towers on the wall and the field." % limit
	if _reserved(state, siege.fortress, section):
		return "Move the defenders off this wall section first."
	var order := SiegeCommand.create(0, SiegeCommand.Action.BUILD_WALL_TOWER, section, [], profile)
	var cost := Doctrine.discount(
		state, "fort_percent", order.fortification_cost(siege.catalog, state.economy)
	)
	if state.gold < cost:
		return "This work costs %d gold." % cost
	var smithy := CampaignSmithy.tower_refusal(state, profile)
	if not smithy.is_empty():
		return smithy
	if not WallTowerWorks.build(siege, section, profile):
		return "A wall tower needs an intact section without a gate."
	CampaignSmithy.pay_tower(state)
	state.pay("fort", cost)
	CampaignFort.store(state, siege)
	return ""


static func _reserved(state: CampaignState, wall: SiegeFortress, wanted: int) -> bool:
	var taken: Dictionary[int, bool] = {}
	for row in state.roster:
		var count := DataConvert.to_int(row.get("fit"))
		var primary := CampaignDeployment.wall_of(row, wall)
		if count <= 0 or primary < 0:
			continue
		if primary == wanted:
			return true
		if wall.ring == null:
			continue
		var plan := CampaignDeployment.modules_of(row)
		if not WallPlaces.valid_modules(wall, plan, count, taken):
			plan = WallPlaces.plan_modules(wall, primary, count, taken, false)
		if CampaignDeployment.modules_of(row).has(wanted) or plan.has(wanted):
			return true
		for id in plan:
			taken[id] = true
	return false


static func mark_saved_tower(siege: SiegeBattle, tower: SiegeTower, data: Dictionary) -> void:
	var section := siege.fortress.segment(tower.section)
	if (
		section != null
		and section.tower_profile != &""
		and tower.site == saved_center(siege, section)
	):
		data["in_wall"] = true


static func restore_marker(
	siege: SiegeBattle, tower: SiegeTower, row: Dictionary, wall_hp: int
) -> void:
	var section := siege.fortress.segment(tower.section)
	if (
		section != null
		and DataConvert.to_bool(row.get("in_wall"))
		and not section.gate
		and section.hp > 0
		and tower.site == saved_center(siege, section)
		and WallTowerWorks.allows(siege.catalog, tower.profile.id)
	):
		WallTowerWorks.install(siege, section, tower.profile.id)
		section.hp = clampi(wall_hp, 0, section.max_hp)


## Save encoding uses a separate numeric band for west sites. Do not clamp malformed
## sites into an edge module, and never reinterpret an encoded rear slot as a front one.
static func saved_center(siege: SiegeBattle, section: SiegeSegment) -> int:
	return WallTowerWorks.site_for(siege.fortress, section, SiegeBattle.default_site(section))


static func accepts_platform_work(
	wall: SiegeFortress, section: int, action: SiegeCommand.Action
) -> bool:
	return (
		wall.west_field
		and wall.west_section(section)
		and (
			action
			in [
				SiegeCommand.Action.BUILD_TOWER,
				SiegeCommand.Action.UPGRADE_POWER,
				SiegeCommand.Action.UPGRADE_RANGE,
			]
		)
	)


static func restore(siege: SiegeBattle, site: int, row: Dictionary, fort: Dictionary) -> void:
	var section := WallTowerWorks.section_for(siege.fortress, site)
	if section == null:
		return
	siege.build_tower(section.index, StringName(str(row["kind"])), site)
	var tower: SiegeTower = siege.towers.get(site)
	if tower == null:
		return
	var front := siege.fortress.segments.size()
	var ring := section.index >= front
	var hp: Array = fort.get("perimeter" if ring else "walls", [])
	var index := section.index - front if ring else section.index
	var wall_hp := DataConvert.to_int(hp[index]) if index in range(hp.size()) else section.hp
	restore_marker(siege, tower, row, wall_hp)
	tower.level = DataConvert.to_int(row["level"], 1)
	tower.branch = DataConvert.to_int(row["branch"]) as SiegeTower.Branch
	tower.hp = clampi(DataConvert.to_int(row["hp"]), 1, tower.max_hp(siege.catalog))
	CampaignTowerAim.restore(siege, tower, row)
