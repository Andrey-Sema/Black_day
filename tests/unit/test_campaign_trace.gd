extends TestCase
## What the log says about a campaign (CampaignTrace): enough to tell what led to a bug.


func test_an_action_names_its_day_result_and_price() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 7, 1, 0)
	var before := CampaignTrace.stocks(state)
	assert_eq(before.size(), 3)
	state.pay("test", 100)
	var line := CampaignTrace.action_line(state, "build", "4 tower", true, "", before)
	assert_eq(
		line, "campaign day 1 MORNING build 4 tower: ok, gold %d (-100)" % (before[0] - 100), line
	)
	var spent := CampaignTrace.stocks(state)
	line = CampaignTrace.action_line(
		state, "build", "x".repeat(500), false, "Not enough gold", spent
	)
	assert_true(line.ends_with(": refused, Not enough gold"), line)
	assert_true(line.length() < 140, "a long order is cut: %d" % line.length())
	line = CampaignTrace.action_line(null, "new", "", false, "", PackedInt64Array())
	assert_true(line.begins_with("no campaign new"), line)


func test_a_refused_battle_says_who_said_no() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := TrialPowers.open_scene(db, "raven_keep", StoryFlow.TRIAL_PROFILE).battle
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	SiegeRefusal.clear()
	SiegeRefusal.no("a tower on the moon")
	var line := CampaignTrace.battle_line(world, state, "refused", 5000)
	for part: String in ["raven_keep day 1 ASSAULT", "C++ REFUSED: refused", "a tower on the moon"]:
		assert_true(part in line, line)
	assert_true("C++ took it in 5 ms" in CampaignTrace.battle_line(world, state, "", 5000))


func test_an_unreadable_save_names_the_field() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 7, 1, 0)
	var text := CampaignCodec.encode(state)
	assert_true(CampaignCodec.decode(text, db) != null)
	assert_true(CampaignCodec.trouble.is_empty(), CampaignCodec.trouble)
	assert_true(CampaignCodec.decode(text.replace("gold", "gald"), db) == null)
	assert_false(CampaignCodec.trouble.is_empty())
