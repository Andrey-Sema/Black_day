extends TestCase
## Bad input must be rejected or survived with a diagnostic — never crash or corrupt state.

const REPLAY_RUN := preload("res://tools/replay_run.gd")

var db: GameDB


func before_each() -> void:
	db = load_db()


func _world() -> SimWorld:
	return BattleSetup.open_field(db, 5, {&"pikeman": 2}, {&"militia": 2})


func test_rejects_malformed_commands() -> void:
	var world := _world()
	assert_false(world.queue_command(null), "null rejected")
	assert_false(
		world.queue_command(MoveCommand.create(5, PackedInt32Array(), Vector2.ONE)), "no squads"
	)
	var nan_point := Vector2(NAN, 0.0)
	assert_false(
		world.queue_command(MoveCommand.create(5, PackedInt32Array([1]), nan_point)), "NaN"
	)
	assert_eq(world.drain_diagnostics().size(), 3, "three diagnostics")
	assert_eq(world.diagnostics.size(), 0, "drained")


func test_late_command_is_rescheduled_not_lost() -> void:
	var world := _world()
	for i in 10:
		world.step()
	var squad_id := world.squads[0].id
	assert_true(
		world.queue_command(MoveCommand.create(3, PackedInt32Array([squad_id]), Vector2(900, 100)))
	)
	world.step()
	assert_eq(world.get_squad(squad_id).order, SimSquad.Order.MOVE, "applied next tick")
	assert_true(world.drain_diagnostics()[0].contains("late"), "late reported")


func test_unknown_unit_ids_are_skipped() -> void:
	var world := SimWorld.new(db, 1, BattleSetup.FIELD)
	assert_true(world.spawn_squad(&"no_such_unit", 0, Vector2(100, 100), Vector2.RIGHT) == null)
	BattleSetup.deploy(world, 0, {&"ghost": 3, &"pikeman": 1}, 500.0, Vector2.RIGHT)
	assert_eq(world.squads.size(), 1, "only the known unit deployed")
	assert_eq(world.drain_diagnostics().size(), 2, "both problems reported")
	assert_empty(world.validate())


func test_missing_data_file_is_reported() -> void:
	var result := DataLoader.load_units_file("res://data/missing.csv", 20)
	assert_true(result.errors.size() == 1 and result.errors[0].contains("not found"))


func test_bug_report_reproduces_the_battle() -> void:
	var replay := Replay.new()
	replay.rng_seed = 99
	replay.setup = {
		"left": BattleSetup.army_to_json({&"pikeman": 3, &"archer": 2}),
		"right": BattleSetup.army_to_json({&"militia": 4}),
		"left_holds": true,
	}
	var original := BattleSetup.from_replay(db, replay)
	var cmd := MoveCommand.create(20, PackedInt32Array([original.squads[0].id]), Vector2(1400, 300))
	original.queue_command(cmd)
	replay.record(cmd)
	for i in 400:
		original.step()
	var path := BugReport.save(replay, original.tick, PackedStringArray(["test"]), "")
	assert_true(path != "", "report saved")
	var loaded := BugReport.load_replay(path)
	assert_true(loaded != null, "report loaded")
	var rerun := BattleSetup.from_replay(db, loaded)
	assert_eq(REPLAY_RUN.inspect(rerun, loaded, original.tick), "")
	assert_eq(rerun.checksum(), original.checksum(), "same battle from report")
	DirAccess.remove_absolute(path)


func test_replay_inspection_submits_engine_orders_after_the_target_spawns() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.commander_replay(1163, 0, 0)
	var original := BattleSetup.from_replay(db, replay)
	var target: SiegeMachine
	for i in 300:
		original.step()
		for engine in original.siege.machines:
			if engine.active() and engine.profile.mode != &"camp":
				target = engine
				break
		if target != null:
			break
	assert_true(target != null, "the first wave spawned an engine")
	if target == null:
		return
	var squad := original.allied_squads(0)[0]
	var order := SiegeCommand.create(
		original.tick + 1, SiegeCommand.Action.ATTACK_ENGINE, target.id, [squad.id]
	)
	assert_true(original.queue_command(order))
	replay.record(order)
	for i in 4:
		original.step()
	var recorded := Replay.from_json(replay.to_json())
	var rerun := BattleSetup.from_replay(db, recorded)
	assert_eq(REPLAY_RUN.inspect(rerun, recorded, original.tick), "")
	assert_false("unknown siege machine" in " ".join(rerun.drain_diagnostics()))
	assert_eq(rerun.checksum(), original.checksum(), "same engine task at the capture tick")
