extends TestCase
## The F9 replay is the actual Raven morning from a Windows Release report.
## Only its replay object is kept: no device, local path, or identifying logs.
const FIXTURE := "res://tests/sim/fixtures/raven_keep_hard_seed1026_replay.json"
const Checked = preload("res://src/core/siege_checked_state.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const GENERATION := 70113


func test_f9_hard_raven_with_field_wall_shooters() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := Replay.from_json(FileAccess.get_file_as_string(FIXTURE))
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(replay.rng_seed, 1026)
	assert_eq(w.commander.difficulty, AssaultDirector.Difficulty.VETERAN)
	assert_true(w.commander.hard)
	assert_eq(w.commander.oaths, 7)
	assert_eq(w.siege.powder_hp, 135)
	assert_eq(w.squads.size(), 17)
	assert_true(w.squads.any(func(s: SimSquad) -> bool: return s.wall_section >= 100000))
	SiegeRefusal.clear()
	var owner := SiegeSession._begin_defense(w, GENERATION, true)
	if owner == null:
		fail(SiegeRefusal.text() + " / " + SiegeRefusal.native())
		return
	assert_eq(owner.snapshot(), Checked.new().capture(w, GENERATION), "actual t0 deployment")
	var reference := BattleSetup.from_replay(db, replay)
	reference.step()
	var plan: PackedInt64Array = owner.frame().first_wave
	assert_eq(plan[0], reference.commander.budget)
	assert_eq(plan[1], reference.commander.spent)
	assert_eq(plan[2], reference.commander.west_spent)
	assert_eq(plan[3], reference.commander.main_section)
	var outcome := _finish(owner, w.siege.assault_end + 2400)
	assert_true(outcome in [0, 1], "the owner must reach a terminal outcome, not refuse a tick")
	var terminal := owner.snapshot()
	var second := SiegeSession._begin_defense(
		BattleSetup.from_replay(db, replay), GENERATION + 1, true
	)
	if second == null:
		fail("repeat refused")
		return
	assert_eq(_finish(second, w.siege.assault_end + 2400), outcome)
	var repeated := second.snapshot()
	repeated[1] = GENERATION
	assert_eq(repeated, terminal, "repeat the exact paid morning to its outcome")


func _finish(owner: SiegeSession, cap: int) -> int:
	for tick in cap:
		if not owner.step():
			# A completed battle refuses the next tick. Any uncompleted
			# refusal is a failure, not a victory or a fallback.
			var end := owner.frame()
			assert_false(DataConvert.to_bool(end.get("aborted")))
			return DataConvert.to_int(end.get("winner"), SimWorld.NO_WINNER)
	return DataConvert.to_int(owner.frame().get("winner"), SimWorld.NO_WINNER)


func test_hard_story_runs_through_live_owner_and_signed_settlement() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	ChallengeLevel.choose(state, 1)
	StoryBot.prepare(db, state)
	assert_empty(state.audit())
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GENERATION + 2):
		fail("Hard morning refused: " + SiegeRefusal.text() + " / " + SiegeRefusal.native())
		return
	while (
		w.tick < w.siege.assault_end + 2400
		and w.get_winner() == SimWorld.NO_WINNER
		and runner.live.stopped.is_empty()
	):
		runner.start(100)
		runner.collect()
		if runner.last_tick_count <= 0:
			break
	assert_true(w.get_winner() in [0, 1])
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(runner.live.stopped.is_empty())
	assert_false(w.cpp_failed)
	assert_empty(w.validate())
	assert_true(w.commander.spent <= w.commander.budget)
	assert_true(w.commander.west_spent <= w.commander.west_budget)
	assert_eq(Verify.verify(state, replay, w, GENERATION + 3), "")
	assert_true(runner.live.settle(state, w))


func test_hard_label_does_not_claim_the_warehouse_is_wrong() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	# Deliberately mismatched state, not an authorized Hard contract.
	state.challenge = 1
	SiegeRefusal.clear()
	assert_false(SiegeSession.Defense.Town.campaign(state, w))
	assert_true("unsupported challenge" in SiegeRefusal.text())
	assert_false("powder store" in SiegeRefusal.text())


func test_hard_day_one_barn_and_other_layouts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	const Play = preload("res://tools/act1_play.gd")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var generation := GENERATION + 100
	for id: String in ["salt_road", "white_mill", "linden_gate", "cinder_yard"]:
		var story := player._story_from_predecessor(id)
		var state := story.prepare(db, id)
		ChallengeLevel.choose(state, 1)
		StoryBot.prepare(db, state)
		assert_true(CampaignBattle.begin(state, false))
		var replay := CampaignBattle.scenario(state, db)
		var w := BattleSetup.from_replay(db, replay)
		assert_true(w.commander.hard)
		assert_eq(w.commander.difficulty, AssaultDirector.Difficulty.VETERAN)
		if id in ["salt_road", "white_mill"]:
			assert_true(w.siege.incidents.barn_gold > 0)
			assert_eq(w.siege.incidents.barn_bandits, id == "white_mill")
		var runner := SimRunner.new(w, false)
		generation += 2
		if not runner.begin_defense(state, generation):
			fail(id + ": refused " + SiegeRefusal.text() + " / " + SiegeRefusal.native())
			continue
		while (
			w.tick < w.siege.assault_end + 2400
			and w.get_winner() == SimWorld.NO_WINNER
			and runner.live.stopped.is_empty()
		):
			runner.start(100)
			runner.collect()
			if runner.last_tick_count <= 0:
				break
		assert_true(w.get_winner() in [0, 1], id + ": no outcome")
		assert_eq(w.cpp_ticks, w.tick, id)
		assert_true(runner.live.stopped.is_empty(), id + ": " + runner.live.stopped)
		assert_false(w.cpp_failed, id)
		assert_empty(w.validate(), id)
		assert_true(w.commander.spent <= w.commander.budget, id)
		assert_eq(Verify.verify(state, replay, w, generation + 1), "", id)
		assert_true(runner.live.settle(state, w), id)
