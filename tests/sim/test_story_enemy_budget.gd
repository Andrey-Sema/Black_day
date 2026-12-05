extends TestCase
## Budget regressions without simulating an entire siege.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_parallel_routes_share_a_non_decreasing_budget_curve() -> void:
	var first := db.rules.director.story_first_day_gold
	var last := db.rules.director.story_last_day_gold
	assert_eq(db.story.stages["salt_road"], db.story.stages["ridge_pass"])
	assert_eq(db.story.stages[db.story.finale], 25)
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
	var rules := db.rules.director
	rules.story_first_day_gold.fill(80000)
	rules.story_last_day_gold.fill(80000)
	state.phase = CampaignState.Phase.ASSAULT
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var camp := EnemyCamp.new()
	camp.day = state.day
	camp.buildings = ["market"]
	var limit := world.commander.budget_ceiling
	assert_true(limit < rules.story_daily_enemy_cap)
	camp.open(world, world.commander, state.day, [])
	assert_eq(world.commander.budget + camp.spent, limit, "market cannot mint past the cap")
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var night := BattleSetup.from_replay(db, replay)
	assert_true(night.commander.budget > 0, "the raid keeps its reserved gold")
	assert_eq(night.commander.budget + world.commander.budget + camp.spent, 80000)
	var copy := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	assert_eq(copy.commander.budget, night.commander.budget)
	assert_eq(copy.checksum(), night.checksum())


func test_story_loot_uses_its_own_caps_and_does_not_change_other_modes() -> void:
	var state := CampaignState.start(db, 3, 0, 0)
	state.story_id = db.story.start
	var supplies := BattleSupplies.new({}, db.rules.economy)
	for i in 5:
		supplies.record_kill(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.salvage(supplies, state, false), 12)
	for i in 300:
		supplies.record_kill(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.salvage(supplies, state, false), 708, "80% of 885, above the old cap")
	assert_eq(CampaignBattle.salvage(supplies, state, true), 300)
	for i in 500:
		supplies.record_kill(db.get_unit(&"halberdier"))
	assert_eq(CampaignBattle.salvage(supplies, state, false), 850)
	assert_eq(CampaignBattle.salvage(supplies, state, true), 300)
	state.story_id = ""
	assert_eq(CampaignBattle.salvage(supplies, state, false), 700)
	assert_eq(CampaignBattle.salvage(supplies, state, true), 280)


func test_no_raid_means_no_reserved_gold_even_with_the_night_raid_oath() -> void:
	var state := CampaignState.start(db, 9, 2, AssaultDirector.Oath.NIGHT_RAIDS)
	state.story_id = db.story.finale
	state.day = 10
	state.duration = 10
	state.phase = CampaignState.Phase.ASSAULT
	var settings: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(settings["story_budget_limit"]), 80000)
	assert_eq(DataConvert.to_int(settings["story_budget"]), 29000)
