extends TestCase
const Profile = preload("res://tests/sim/test_session_campaign.gd")
const GEN := 6005


func _play(threaded: bool, finish: bool) -> void:
	var db := GameDB.load_default(20)
	var saved := StoryProfile.new()
	saved.completed.append(db.story.start)
	var state := saved.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var source := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, source)
	var runner := SimRunner.new(w, threaded)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(runner.begin_assault(state, GEN))
		runner.start(1)
		runner.collect()
		assert_eq(w.tick, 1)
		assert_eq(w.cpp_ticks, 0)
		return
	if not runner.begin_assault(state, GEN):
		fail("not admitted")
		return
	var fixture := Profile.new()
	var ref := fixture._ridge(db, 71, true)
	fixture._orders(ref)
	assert_false(
		runner.queue_command(MoveCommand.create(1, PackedInt32Array([1]), Vector2(500, 250)))
	)
	assert_eq(w._pending.size(), 0)
	for cmd: SimCommand in ref._pending:
		assert_true(runner.queue_command(cmd))
		source.record(cmd)
	var target := w.siege.assault_end if finish else 18
	var read := 0
	while w.tick < target:
		var before := w.tick
		var span := mini(target - w.tick, 4)
		runner.start(span)
		var out := runner.collect()
		if w.tick != before + span:
			fail("stopped %d: %s" % [w.tick, runner.live.stopped])
			return
		read += out.size()
		assert_eq(w.cpp_ticks, w.tick)
		assert_eq(runner.last_tick_count, span)
	assert_eq(runner.live.frames, ceili(target / 4.0))
	if finish:
		assert_true(read > 0)
		var witness := BattleWitness.new(db, source, w)
		witness.start(false)
		assert_eq(witness.verdict, BattleWitness.Verdict.HONEST)
		assert_true(w.siege.winner != SimWorld.NO_WINNER)
		assert_true(runner.live.settle(state, w))
		assert_eq(state.day, 2)
		assert_false(runner.live.settle(state, w))
	else:
		w.step()
		assert_eq(w.tick, target)
		w.cpp_generation += 1
		runner.start(1)
		runner.collect()
		assert_eq(w.tick, target)
		assert_true(not runner.live.stopped.is_empty())
		assert_false(runner.begin_assault(state, GEN + 1))


func test_threaded_owner_steps_once_and_stops_on_stale_generation() -> void:
	_play(true, false)


func test_single_owner_reaches_terminal_tick_and_settles_once() -> void:
	_play(false, true)
