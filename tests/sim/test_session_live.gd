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


func test_restore_rejects_a_bad_digest_and_keeps_held_order_single_use() -> void:
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var setup := CampaignBattle.scenario(state, db)
	var active := SimRunner.new(BattleSetup.from_replay(db, setup), false)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(active.begin_assault(state, GEN))
		return
	assert_true(active.begin_assault(state, GEN))
	var squad := active.world.allied_squads(1)[0]
	var ids := PackedInt32Array([squad.id])
	var cmds: Array[SimCommand] = [
		MoveCommand.create(1, ids, squad.anchor + Vector2(-255.75, 52.125)),
		SetFormationCommand.create(48, ids, FormationDef.Kind.LOOSE)
	]
	assert_true(active.queue_command(cmds[0]))
	active.start(47)
	active.collect()
	assert_true(active.queue_command(cmds[1]))
	var original := active.live.owner.snapshot()
	var digest := BattleSave.Proof.claim(active.world)
	var before := CampaignCodec.encode(state)
	var bad := SimRunner.new(BattleSetup.from_replay(db, setup), false)
	assert_true(bad.begin_assault(state, GEN + 1))
	assert_false(bad.live.restore(bad.world, 47, cmds, digest + "0"))
	assert_true(active.live.owner.snapshot() == original)
	assert_eq(CampaignCodec.encode(state), before)
	var good := SimRunner.new(BattleSetup.from_replay(db, setup), false)
	assert_true(good.begin_assault(state, GEN + 2))
	assert_true(good.live.restore(good.world, 47, cmds, digest))
	assert_eq(good.world._pending.size(), 1)
	assert_eq(good.world.cpp_ticks, 47)
	assert_false(good.live.restore(good.world, 47, cmds, digest))
	for runner in [active, good] as Array[SimRunner]:
		runner.start(3)
		runner.collect()
		assert_eq(runner.world._pending.size(), 0)
		assert_eq(runner.world.cpp_ticks, 50)
		assert_eq(runner.world.get_squad(squad.id).formation, FormationDef.Kind.LOOSE)
		assert_eq(runner.live.owner.frame().commands, 2)
	assert_eq(BattleSave.Proof.claim(active.world), BattleSave.Proof.claim(good.world))


func test_refused_display_batch_never_claims_a_completed_native_tick() -> void:
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(runner.begin_assault(state, GEN))
		return
	assert_true(runner.begin_assault(state, GEN))
	assert_true(runner.live.enable_display(w))
	assert_false(runner.live.enable_display(w), "single scene consumer")
	runner.start(1)
	assert_empty(runner.collect())
	assert_eq(w.cpp_ticks, 1)
	assert_eq(runner.live.display.latest().tick, 1)
	runner.live.take_display(w)
	runner.live.display.end()
	runner.start(1)
	assert_empty(runner.collect())
	assert_true(w.cpp_failed)
	assert_eq(runner.live.applied, 1)
	assert_eq(w.cpp_ticks, 1)
	assert_eq(runner.last_tick_count, 0)
	assert_empty(runner.live.take_display(w))
	assert_true(runner.live.stopped.contains("display refused"))


## A powder store blown up on an earlier day of an expedition stays a ruin. The next day is
## still admitted on the C++ owner, which used to refuse the whole day at bootstrap.
func test_next_day_after_the_powder_store_fell_is_admitted() -> void:
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	story.completed.append("iron_chapel")
	var state := story.prepare(db, "watch_ford")
	assert_true(CampaignBattle.begin(state, false))
	var first := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	first.siege.powder_hp = 0
	assert_true(ExpeditionFront.withdraw(state, first))
	assert_eq(state.day, 2)
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(w.siege.powder_hp, 0)
	var runner := SimRunner.new(w, false)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(runner.begin_assault(state, GEN))
		return
	assert_true(runner.begin_assault(state, GEN))
	runner.start(20)
	runner.collect()
	assert_true(runner.live.stopped.is_empty())
	assert_eq(w.cpp_ticks, 20)
	assert_eq(w.siege.powder_hp, 0)
