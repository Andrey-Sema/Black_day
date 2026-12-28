extends TestCase


func _play(db: GameDB, id: String, day: int = 1) -> CampaignState:
	var profile := StoryProfile.new()
	if id != StoryOpening.RAVEN:
		profile.completed.append(StoryOpening.RAVEN)
	var state := profile.prepare(db, id)
	state.day = day
	return state


func _world(db: GameDB, state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_raven_reserve_must_be_held_by_a_live_squad() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _play(db, StoryOpening.RAVEN)
	var world := _world(db, state)
	var task := world.opening
	assert_true(task != null and task.kind == "reserve")
	assert_false(task.complete)
	# Playtest 0.26.0: behind the keep its picture stood over the circle.
	assert_true(world.supplies != null and world.supplies.well_mustering)
	var keep := world.siege.keep.point
	assert_true(task.point.y - task.radius > keep.y, "in front of the keep, clear of it")
	assert_true(world.siege.fortress.courtyard_bounds().has_point(task.point))
	# A freshly mustered garrison is not an assigned reserve.
	for t in range(1, task.needed + 8):
		world.tick = t
		task.update(world)
	assert_eq(task.held, 0)
	assert_false(task.complete)
	var squad := world.spawn_squad(&"swordsman", 0, task.point, Vector2.RIGHT)
	for t in range(1, task.needed + 8):
		world.tick = t
		task.update(world)
	assert_true(task.complete)
	state.powder = 0
	StoryOpening.finish(state, world)
	assert_eq(state.powder, StoryOpening.reward(db, StoryOpening.RAVEN))
	state.day = state.duration
	assert_true(_world(db, state).opening == null)
	squad.routed = true
	task.complete = false
	task.held = 0
	world.tick = 4
	task.update(world)
	assert_eq(task.held, 0)


func test_convoy_waits_for_escort_and_gate_and_records_only_success() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _play(db, StoryOpening.SALT, 5)
	var world := _world(db, state)
	var task := world.opening
	assert_true(task != null and task.kind == "escort")
	var start := task.point
	for t in range(1, 13):
		world.tick = t
		task.update(world)
	assert_eq(task.point, start)
	StoryOpening.finish(state, world)
	assert_false(state.opening_convoy_saved)
	var escort := world.spawn_squad(&"pikeman", 0, task.point, Vector2.LEFT)
	var threat := world.spawn_squad(&"militia", 1, task.point, Vector2.LEFT, 1)
	world.tick = 16
	task.update(world)
	assert_true(task.blocked and task.point == start)
	for unit in threat.members:
		unit.state = SimUnit.State.DEAD
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	for t in range(17, 181):
		world.tick = t
		escort.anchor = task.point
		task.update(world)
	assert_false(task.complete)
	assert_true(task.point.x >= wall.center(gate).x + wall.half_width)
	gate.leaves_open = true
	gate.grate_raised = true
	for t in range(181, 400):
		world.tick = t
		escort.anchor = task.point
		task.update(world)
	assert_true(task.complete)
	StoryOpening.finish(state, world)
	assert_true(state.opening_convoy_saved)


func test_fork_is_optional_and_support_survives_a_signed_checkpoint() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed.append(StoryOpening.RAVEN)
	var salt := profile.prepare(db, StoryOpening.SALT)
	salt.opening_convoy_saved = true
	salt.day = salt.duration
	salt.phase = CampaignState.Phase.VICTORY
	assert_true(profile.record_victory(db))
	var choices := profile.unlocked(db.story)
	assert_true("white_mill" in choices and StoryOpening.RIDGE in choices)
	var restored := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(restored != null)
	assert_eq(restored.opening_pending, StoryOpening.SUPPLY)
	var ridge := restored.prepare(db, StoryOpening.RIDGE)
	assert_eq(ridge.opening_support, StoryOpening.SUPPLY)
	assert_eq(restored.opening_pending, 0)
	var ready := CampaignCodec.decode(CampaignCodec.encode(ridge), db)
	assert_eq(ready.opening_support, StoryOpening.SUPPLY)
	assert_eq(ready.powder, ridge.powder)
	ridge.day = ridge.duration
	ridge.phase = CampaignState.Phase.VICTORY
	assert_true(restored.record_victory(db))
	assert_eq(restored.route_progress(db.story), 2)
	assert_true("iron_chapel" in restored.unlocked(db.story))
	assert_true("white_mill" in restored.unlocked(db.story))
	var next := restored.prepare(db, "white_mill")
	assert_eq(next.opening_support, StoryOpening.PASS)
	var support := {}
	var regular := {}
	StoryEnemyBudget.configure(next, db, false, support)
	next.opening_support = 0
	StoryEnemyBudget.configure(next, db, false, regular)
	assert_true(
		DataConvert.to_int(support["story_budget"]) < DataConvert.to_int(regular["story_budget"])
	)
	assert_eq(regular["story_budget_limit"], support["story_budget_limit"])


func test_ridge_relief_is_deferred_not_extra_and_old_replays_stay_compatible() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _play(db, StoryOpening.RIDGE)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var mirror := BattleSetup.from_replay(db, replay)
	var legacy := CampaignBattle.scenario(state, db)
	var settings: Dictionary = legacy.setup["campaign"]
	settings.erase("opening_v1")
	var old := BattleSetup.from_replay(db, legacy)
	assert_true(old.opening == null)
	assert_true(world.opening != null)
	assert_true(old.alive_count(0) > world.alive_count(0))
	assert_eq(world.checksum(), mirror.checksum())
	world.tick = world.opening.deadline
	mirror.tick = mirror.opening.deadline
	world.opening.update(world)
	mirror.opening.update(mirror)
	assert_true(world.opening.complete)
	assert_eq(world.alive_count(0), old.alive_count(0))
	assert_eq(world.checksum(), mirror.checksum())
