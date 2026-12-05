class_name CampaignWallTower
extends RefCounted
## Campaign preparation and persistence of a bastion integrated in the masonry.


## Reserves a replacement bastion on an unoccupied, intact wall; charges only after placement.
static func buy(
	state: CampaignState, siege: SiegeBattle, section: int, profile: StringName
) -> String:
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
	if not WallTowerWorks.build(siege, section, profile):
		return "A wall tower needs an intact section without a gate."
	state.pay("fort", cost)
	CampaignFort._store(state, siege)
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
		if plan.has(wanted):
			return true
		for id in plan:
			taken[id] = true
	return false


static func mark_saved_tower(siege: SiegeBattle, tower: SiegeTower, data: Dictionary) -> void:
	var section := siege.fortress.segments[tower.section]
	if section.tower_profile != &"" and tower.site == SiegeBattle.default_site(section):
		data["in_wall"] = true


static func restore_marker(
	siege: SiegeBattle, tower: SiegeTower, row: Dictionary, wall_hp: int
) -> void:
	var section := siege.fortress.segments[tower.section]
	if (
		DataConvert.to_bool(row.get("in_wall"))
		and not section.gate
		and section.hp > 0
		and tower.site == SiegeBattle.default_site(section)
		and WallTowerWorks.allows(siege.catalog, tower.profile.id)
	):
		WallTowerWorks.install(siege, section, tower.profile.id)
		section.hp = clampi(wall_hp, 0, section.max_hp)
