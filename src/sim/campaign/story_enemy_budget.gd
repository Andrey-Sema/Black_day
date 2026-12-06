class_name StoryEnemyBudget
extends RefCounted
## A fresh paid budget each story day, with a deterministic carve-out for that night's raid.
## No unused gold rolls forward. The camp spends from the daylight envelope, not a second purse.


static func configure(state: CampaignState, db: GameDB, raid: bool, settings: Dictionary) -> void:
	var director := db.rules.director
	var cap := director.story_daily_enemy_cap
	# The raid flag is already set when a night replay is created, so raid_due() alone would
	# no longer report it. Both phases must reserve exactly the same amount from the daily cap.
	var reserve := (
		mini(_raid_gold(state, db), cap / 2)
		if raid or CampaignBattle.defense_raid_due(state)
		else 0
	)
	var limit := reserve if raid else cap - reserve
	settings["story_budget_limit"] = limit
	var gold := reserve if raid else mini(_assault_gold(state, db), limit)
	if not raid and state.day == 1 and state.opening_support == StoryOpening.PASS:
		gold = maxi(
			StoryCatalog.MIN_BUDGET,
			gold * (100 - StoryOpening.reward(db, StoryOpening.RIDGE)) / 100
		)
	var fort: Dictionary = settings.get("fort", {})
	var west_field := not state.story_assault and DataConvert.to_bool(fort.get("west_field"))
	if west_field:
		fort[CampaignFort.WEST_MARCH] = true  # New day/raid only; do not move an active replay.
	if raid and west_field:
		settings["west_raid"] = true
	if not raid and west_field:
		# The whole day's purse (with the second front's bonus, inside the cap) splits by a
		# fixed share: the east keeps the rest, its camp included (70/30 by default).
		var combined := mini(gold + gold * director.west_front_bonus_percent / 100, limit)
		var west := combined * director.west_front_share_percent / 100
		settings["west_budget"] = west
		gold = combined - west
	settings["story_budget"] = gold


static func install(world: SimWorld, configuration: Dictionary) -> bool:
	if not configuration.has("story_budget") or str(configuration.get("mission", "")).is_empty():
		return false
	var commander := world.commander
	var ceiling := world.db.rules.director.story_daily_enemy_cap
	commander.budget_ceiling = clampi(
		DataConvert.to_int(configuration.get("story_budget_limit"), ceiling), 0, ceiling
	)
	commander.budget = clampi(
		DataConvert.to_int(configuration["story_budget"]), 0, commander.budget_ceiling
	)
	commander.west_raid = (
		world.siege.fortress.west_field
		and commander.raid
		and DataConvert.to_bool(configuration.get("west_raid"))
	)
	if world.siege.fortress.west_field and not commander.raid:
		commander.west_budget = clampi(
			DataConvert.to_int(configuration.get("west_budget")),
			0,
			commander.budget_ceiling - commander.budget
		)
	return true


static func _assault_gold(state: CampaignState, db: GameDB) -> int:
	var director := db.rules.director
	var stage := clampi(
		DataConvert.to_int(db.story.stages.get(state.story_id)),
		0,
		director.story_first_day_gold.size() - 1
	)
	var first := director.story_first_day_gold[stage]
	var last := director.story_last_day_gold[stage]
	var span := state.duration - 1
	var elapsed := clampi(state.day - 1, 0, span)
	var gold := last if span <= 0 else first + ((last - first) * elapsed + span / 2) / span
	return gold * director.by_challenge(director.challenge_budget_percent, state.challenge) / 100


## The rebalance replaces the daylight curve, not the existing raid strength or schedule.
static func _raid_gold(state: CampaignState, db: GameDB) -> int:
	var director := db.rules.director
	var gold := director.raid_budget + director.enemy_bonus_gold
	if CampaignEvents.hard(state):
		gold += db.rules.events.hard_enemy_gold
	for previous_day in range(1, state.day):
		gold += roundi(gold * director.day_budget_growth / 100.0)
	var level := clampi(state.difficulty + state.challenge, 0, 2)
	return gold * director.raid_percent[level] / 100
