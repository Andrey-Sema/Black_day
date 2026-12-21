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
	var built := DataConvert.to_int(report["towers"])
	assert_true(built > 0, "towers were built")
	assert_true(
		built == rules.assist_towers or DataConvert.to_int(report["upgrades"]) > 0,
		"towers the wall had no room for went into upgrades"
	)
	assert_eq(
		state.roster.size(),
		(
			squads
			- DataConvert.to_int(report["dismissed"])
			+ DataConvert.to_int(report["ranged"])
			+ DataConvert.to_int(report["melee"])
			+ DataConvert.to_int(report["elite"])
		)
	)
	assert_eq(state.barracks_upgrades, DataConvert.to_int(report["raised"]))
	assert_eq(DefenseBot.CampaignDay._morning(db, state).towers.size(), towers + built)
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


## Rank-5 squads need the castle at rank 2; the elite reinforcement buys it, raises barracks to
## level 2 for the room and hires them (author, 20.12.2026). The owner does not admit a rank-2
## castle yet, so Assist.reinforce keeps this branch only when the day stays on C++.
func test_elite_reinforcement_buys_castle_rank_two_and_rank_five_squads() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var state := player._story_from_predecessor("white_mill").prepare(db, "white_mill")
	if state == null:
		fail("Could not prepare White Mill")
		return
	StoryBot.prepare(db, state)
	var before := _tier_five(db, state)
	var report := Assist._reinforce(db, state, true, true)
	assert_eq(state.building_count("castle"), 2)
	assert_true(DataConvert.to_int(report["elite"]) > 0, "rank-5 squads were hired")
	assert_true(state.barracks_upgrades > 0, "barracks were raised for the room")
	assert_eq(_tier_five(db, state) - before, DataConvert.to_int(report["elite"]))
	assert_true(state.roster.size() <= state.squad_cap())
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db) != null, "it saves")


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


func _tier_five(db: GameDB, state: CampaignState) -> int:
	var count := 0
	for row: Dictionary in state.roster:
		if db.get_unit(StringName(str(row["kind"]))).tier == 5:
			count += 1
	return count
