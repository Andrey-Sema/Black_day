extends TestCase
## Bad input must be rejected or survived with a diagnostic — never crash or corrupt state.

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
	for c in loaded.commands:
		rerun.queue_command(c)
	for i in 400:
		rerun.step()
	assert_eq(rerun.checksum(), original.checksum(), "same battle from report")
	DirAccess.remove_absolute(path)
