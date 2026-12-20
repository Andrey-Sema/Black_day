extends TestCase
## The tool's reinforcement after a lost day (tools/act1_bot_assist.gd): it buys the configured
## shooters, infantry and towers, records its gold openly and leaves the day admitted on C++.
const Play = preload("res://tools/act1_play.gd")
const Assist = preload("res://tools/act1_bot_assist.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")


func test_reinforcement_buys_squads_and_towers_with_visible_gold() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var state := player._story_from_predecessor("white_mill").prepare(db, "white_mill")
	if state == null:
		fail("Could not prepare White Mill")
		return
	StoryBot.prepare(db, state)
	var squads := state.roster.size()
	var towers := DefenseBot.CampaignDay._morning(db, state).towers.size()
	var report := Assist.reinforce(db, state)
	var rules := db.rules.act1_bot
	assert_true(DataConvert.to_int(report["ranged"]) > 0, "shooters were hired")
	assert_true(DataConvert.to_int(report["melee"]) > 0, "infantry was hired")
	assert_eq(DataConvert.to_int(report["towers"]), rules.assist_towers)
	assert_eq(
		state.roster.size(),
		squads + DataConvert.to_int(report["ranged"]) + DataConvert.to_int(report["melee"])
	)
	assert_eq(
		DefenseBot.CampaignDay._morning(db, state).towers.size(), towers + rules.assist_towers
	)
	var granted := 0
	for row: Array in state.ledger.to_array():
		if str(row[1]) == Assist.ASSIST:
			granted += DataConvert.to_int(row[2])
	assert_eq(granted, DataConvert.to_int(report["granted"]), "every granted coin is in the book")
	assert_true(granted > 0)
	assert_false(state.check_integrity(), "a reinforced tool campaign is not a verified one")
	var reloaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(reloaded != null, "a reinforced morning loads again, so a later day can retry")
	assert_true(reloaded == null or not reloaded.verified, "and it stays unverified")
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_defense(state, 1), "the reinforced morning stays on C++")


## A held line lives into the second wave, where the recruit director may roll a hidden reserve
## (AssaultRuses.RESERVE). The owner used to refuse that wave at tick 1370 of Raven Keep's
## reinforced third day; it must now play the battle to an outcome.
func test_reinforced_raven_third_day_survives_a_hidden_reserve_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var path := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(path), db)
	if state == null:
		fail("Raven Keep third morning checkpoint must load")
		return
	DefenseBot.CampaignDay.prepare(db, state)
	Assist.reinforce(db, state)
	var result := Play.new(db)._battle(state, false, Play.Scene.new())
	assert_true(
		result.is_empty() or result == Play.LOST, "the owner reaches an outcome: %s" % result
	)
