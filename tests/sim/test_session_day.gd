extends TestCase
## Full-day ownership and settlement. Each side is rebuilt independently at
## dawn. Only the reference ever advances a GDScript world.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const COMPARED_DAYS := 2
const Fixture = preload("res://tests/sim/test_session_campaign.gd")


func _play(
	db: GameDB, reference: CampaignState, day: Day, generation: int, recruit: bool
) -> SimWorld:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(reference, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var fixture := Fixture.new()
	var orders := fixture._orders(w)
	assert_empty(fixture.failures)
	var rec := Recorder.new()
	var owner := day.session
	var events := 0
	for tick in range(1, w.siege.assault_end + 1):
		if w.get_winner() != SimWorld.NO_WINNER:
			break
		var valid := false
		if recruit and tick in [101, 1802]:
			assert_false(owner.hire(&"unknown"))
			assert_true(w.queue_command(AssaultPlayerCommand.hire(tick, &"archer")))
			valid = owner.hire(&"archer")
		elif recruit and tick in [102, 1803]:
			var s := w.assault_player.hired.back() as SimSquad
			var at := w.siege.keep.point
			assert_true(
				w.queue_command(AttackMoveCommand.create(tick, PackedInt32Array([s.id]), at))
			)
			valid = owner.step(
				PackedInt64Array([SiegeSession.Command.ATTACK_MOVE, s.id, at.x, at.y])
			)
		else:
			valid = owner.step(orders if tick == 1 else PackedInt64Array())
		if not valid:
			fail("rejected day %d tick %d" % [generation, tick])
			return null
		w.step()
		events += w.events.size()
		if rec.capture(w, generation) != owner.snapshot():
			fail("snapshot differs day %d tick %d" % [generation, tick])
			return null
	assert_false(owner.step())
	var report: Dictionary = owner._native.call(&"receipt", generation, w.tick)
	assert_eq(report.events, events)
	assert_eq(report.winner, w.get_winner())
	assert_eq(report.powder, w.supplies.powder)
	assert_eq(report.spent, w.assault_player.spent)
	assert_eq(w.assault_player.hired.size(), 2 if recruit else 0)
	var walls: PackedInt64Array = report.walls
	for i in walls.size():
		assert_eq(walls[i], w.siege.fortress.segment(i).hp)
	return w


## The owner plays a later day on its own: its battle since the third morning is its own rule
## (docs/ACT1_CPP.md), only the ends and the settlement are checked.
func _alone(day: Day, generation: int) -> int:
	var owner := day.session
	while owner.step():
		pass
	var ticks := DataConvert.to_int(owner.frame().tick)
	var report: Dictionary = owner._native.call(&"receipt", generation, ticks)
	assert_true(DataConvert.to_int(report.winner) in [0, 1])
	return ticks


func _campaign(seed_value: int, expected: Array, recruit: bool = false) -> void:
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	for i in expected.size():
		var generation := 7100 + i
		var target := other.battle
		assert_true(CampaignBattle.begin(state, false))
		assert_true(CampaignBattle.begin(target, false))
		var day := Day.new()
		var admitted := day.begin(target, db, generation)
		if not NativeBridge.enabled or not NativeBridge.available():
			assert_false(admitted)
			return
		if not admitted:
			fail("cold start refused on day %d" % (i + 1))
			return
		assert_false(day.settle(target, generation))
		if i >= COMPARED_DAYS:
			assert_eq(_alone(day, generation), expected[i], "day %d" % (i + 1))
			assert_false(day.settle(target, generation - 1))
			assert_true(day.settle(target, generation))
			assert_false(day.settle(target, generation))
			state = target
			if i + 1 < expected.size():
				assert_eq(target.phase, CampaignState.Phase.MORNING)
				other = StoryCodec.decode(StoryCodec.encode(other), db)
				story = StoryCodec.decode(StoryCodec.encode(other), db)
				state = story.battle
			continue
		var result := _play(db, state, day, generation, recruit)
		if result == null:
			return
		assert_eq(result.tick, expected[i])
		var before := StoryCodec.encode(other)
		assert_false(day.settle(target, generation - 1))
		assert_false(day.settle(state, generation))
		assert_true(StoryCodec.encode(other) == before)
		target.gold -= 1
		assert_false(day.settle(target, generation))
		target.gold += 1
		assert_true(StoryCodec.encode(other) == before)
		assert_true(CampaignBattle.settle(state, result))
		assert_true(day.settle(target, generation))
		var save := StoryCodec.encode(other)
		assert_true(save == StoryCodec.encode(story), "settlement differs on day %d" % (i + 1))
		assert_false(day.settle(target, generation))
		assert_true(save == StoryCodec.encode(other))
		if i + 1 < expected.size():
			assert_eq(target.phase, CampaignState.Phase.MORNING)
			other = StoryCodec.decode(save, db)
			story = StoryCodec.decode(StoryCodec.encode(story), db)
			state = story.battle
	if not recruit:
		var taken: int = expected.back() < 3800
		assert_eq(state.phase, CampaignState.Phase.VICTORY if taken else CampaignState.Phase.DEFEAT)


func test_second_day_capture_and_one_shot_receipt() -> void:
	_campaign(1785, [3800, 3756])


func test_five_days_reload_and_veteran_progress() -> void:
	_campaign(71, [3800, 3800, 3800, 3800, 3800])


func test_paid_hires_around_reserve_and_march() -> void:
	_campaign(71, [3800], true)
