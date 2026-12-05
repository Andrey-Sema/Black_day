extends TestCase
## Same seed + same setup + same commands must give bit-identical battles.
## If this fails, replays, bug reports and balance numbers can no longer be trusted.

var db: GameDB


func before_each() -> void:
	db = load_db()


func _make_world(rng_seed: int) -> SimWorld:
	return BattleSetup.open_field(
		db,
		rng_seed,
		{&"pikeman": 8, &"arquebusier": 6, &"gendarme": 4},
		{&"swordsman": 8, &"archer": 6, &"scout_rider": 4}
	)


func test_same_seed_same_battle() -> void:
	var a := _make_world(1234)
	var b := _make_world(1234)
	for i in 900:
		a.step()
		b.step()
		if i % 60 == 0 and a.checksum() != b.checksum():
			fail("diverged at tick %d" % a.tick)
			return
	assert_eq(a.checksum(), b.checksum(), "final checksum")


func test_different_seed_differs() -> void:
	var a := _make_world(1)
	var b := _make_world(2)
	for i in 900:
		a.step()
		b.step()
	assert_true(a.checksum() != b.checksum(), "seed affects outcome")


func test_replay_roundtrip_reproduces_battle() -> void:
	var original := _make_world(77)
	original.set_team_advance(0, 0.0)
	var replay := Replay.new()
	replay.setup_id = "test_open_field"
	replay.rng_seed = 77
	var ids := PackedInt32Array()
	for squad in original.squads:
		if squad.team == 0 and ids.size() < 6:
			ids.append(squad.id)
	replay.record(MoveCommand.create(30, ids, Vector2(1200, 200)))
	replay.record(MoveCommand.create(200, ids, Vector2(1500, 450)))
	for cmd in replay.commands:
		original.queue_command(cmd)
	for i in 600:
		original.step()

	var loaded := Replay.from_json(replay.to_json())
	assert_true(loaded != null, "replay parsed")
	var rerun := _make_world(loaded.rng_seed)
	rerun.set_team_advance(0, 0.0)
	for cmd in loaded.commands:
		rerun.queue_command(cmd)
	for i in 600:
		rerun.step()
	assert_eq(rerun.checksum(), original.checksum(), "replay checksum")


func test_version_two_replay_keeps_default_move_behavior() -> void:
	var replay := (
		Replay
		. from_dict(
			{
				"version": 2,
				"seed": 99,
				"commands": [{"type": "move", "tick": 1, "squad_ids": [1], "point": [400, 200]}],
			}
		)
	)
	assert_true(replay != null)
	var movement := replay.commands[0] as MoveCommand
	assert_true(movement != null)
	assert_eq(movement.arrangement, FormationPlan.Arrangement.LINE)
	assert_false(movement.queued)


func test_tick_profile_observes_the_real_tick_without_changes() -> void:
	var a := _make_world(11)
	var b := _make_world(11)
	var trace: Array[StringName] = []
	for i in 60:
		trace.clear()
		a.step(func(phase: StringName) -> void: trace.append(phase))
		b.step()
	assert_eq(a.checksum(), b.checksum())
	assert_eq(
		PackedStringArray(trace),
		PackedStringArray(
			["commands", "director", "squad_ai", "unit_ai", "impacts", "movement", "cleanup"]
		)
	)
