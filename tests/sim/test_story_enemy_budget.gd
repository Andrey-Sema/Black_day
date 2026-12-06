extends TestCase
## Budget regressions without simulating an entire siege.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_parallel_routes_share_a_non_decreasing_budget_curve() -> void:
	var first := db.rules.director.story_first_day_gold
	var last := db.rules.director.story_last_day_gold
	assert_eq(db.story.stages["salt_road"], db.story.stages["ridge_pass"])
	assert_eq(db.story.stages["last_ember"], 25)
	assert_eq(db.story.stages[db.story.finale], StoryCatalog.ROUTE_DEPTH_COUNT - 1)
	for id: String in db.story.order:
		var stage := db.story.stages[id]
		assert_true(last[stage] >= first[stage], id)
		for next: String in db.story.next_after(id):
			var next_stage := db.story.stages[next]
			assert_true(next_stage > stage, next)
			assert_true(first[next_stage] >= first[stage], next)
			assert_true(last[next_stage] >= last[stage], next)


func test_raid_and_market_cannot_break_the_shared_daily_cap() -> void:
	var state := CampaignState.start(db, 9, 2, AssaultDirector.Oath.NIGHT_RAIDS)
	state.story_id = db.story.finale
	state.challenge = 1
	state.day = 8
	state.duration = 10
	state.fort["west_field"] = true
	var rules := db.rules.director
	rules.story_first_day_gold.fill(rules.story_daily_enemy_cap)
	rules.story_last_day_gold.fill(rules.story_daily_enemy_cap)
	state.phase = CampaignState.Phase.ASSAULT
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var camp := EnemyCamp.new()
	camp.day = state.day
	camp.buildings = ["market"]
	var limit := world.commander.budget_ceiling
	assert_true(limit < rules.story_daily_enemy_cap)
	camp.open(world, world.commander, state.day, [])
	assert_true(world.commander.west_budget > 0)
	assert_eq(
		world.commander.budget + world.commander.west_budget + camp.spent,
		limit,
		"market cannot mint past the cap, including the west detachment"
	)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var night := BattleSetup.from_replay(db, replay)
	assert_true(night.commander.budget > 0, "the raid keeps its reserved gold")
	assert_eq(night.commander.west_budget, 0)
	assert_eq(
		night.commander.budget + world.commander.budget + world.commander.west_budget + camp.spent,
		140000
	)
	var copy := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	assert_eq(copy.commander.budget, night.commander.budget)
	assert_eq(copy.checksum(), night.checksum())


func test_story_loot_uses_its_own_caps_and_does_not_change_other_modes() -> void:
	var state := CampaignState.start(db, 3, 0, 0)
	state.story_id = db.story.start
	var supplies := BattleSupplies.new({}, db.rules.economy)
	for i in 5:
		supplies.record_kill(db.get_unit(&"militia"))
	assert_eq(supplies.salvage(state, false, db.story), 12)
	for i in 300:
		supplies.record_kill(db.get_unit(&"militia"))
	assert_eq(supplies.salvage(state, false, db.story), 750, "80% of 885 with the additional 6%")
	assert_eq(supplies.salvage(state, true, db.story), 300)
	for i in 500:
		supplies.record_kill(db.get_unit(&"halberdier"))
	assert_eq(supplies.salvage(state, false, db.story), 850)
	assert_eq(supplies.salvage(state, true, db.story), 300)
	state.story_id = ""
	assert_eq(supplies.salvage(state, false, db.story), 700)
	assert_eq(supplies.salvage(state, true, db.story), 280)


func test_no_raid_means_no_reserved_gold_even_with_the_night_raid_oath() -> void:
	var state := CampaignState.start(db, 9, 2, AssaultDirector.Oath.NIGHT_RAIDS)
	state.story_id = "last_ember"
	state.day = 10
	state.duration = 10
	state.phase = CampaignState.Phase.ASSAULT
	var settings: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(settings["story_budget_limit"]), 140000)
	assert_eq(DataConvert.to_int(settings["story_budget"]), 29000)


func test_loot_caps_follow_the_act_on_every_campaign_branch() -> void:
	var assault: Array[int] = [850, 1070, 1290, 1510, 1730, 1950, 2170, 2390, 2610]
	var raid: Array[int] = [300, 350, 400, 450, 500, 550, 600, 650, 700]
	var state := CampaignState.start(db, 3, 0, 0)
	var supplies := BattleSupplies.new({}, db.rules.economy)
	for i in 2000:
		# Drive the synthetic bounty above the Act IX cap, rather than testing an unsaturated value.
		supplies.record_kill(db.get_unit(&"militia"))
	for id: String in db.story.order:
		state.story_id = id
		var act := DataConvert.to_int(db.story.nodes[id]["act"])
		assert_eq(supplies.salvage(state, false, db.story), assault[act - 1], id)
		assert_eq(supplies.salvage(state, true, db.story), raid[act - 1], id)
