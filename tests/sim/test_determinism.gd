extends TestCase
## Same seed + same setup + same commands must give bit-identical battles.
## If this fails, replays, bug reports and balance numbers can no longer be trusted.

var db: GameDB


func before_each() -> void:
	db = load_db()


func _make_world(rng_seed: int) -> SimWorld:
	return BattleSetup.open_field(
		db, rng_seed, {&"pikeman": 30, &"arquebusier": 20}, {&"swordsman": 30, &"archer": 20}
	)


func test_same_seed_same_battle() -> void:
	var a := _make_world(1234)
	var b := _make_world(1234)
	for i in 600:
		a.step()
		b.step()
		if i % 60 == 0 and a.checksum() != b.checksum():
			fail("diverged at tick %d" % a.tick)
			return
	assert_eq(a.checksum(), b.checksum(), "final checksum")


func test_different_seed_differs() -> void:
	var a := _make_world(1)
	var b := _make_world(2)
	for i in 1200:
		a.step()
		b.step()
	assert_true(a.checksum() != b.checksum(), "seed affects outcome")


func test_replay_roundtrip_reproduces_battle() -> void:
	var original := _make_world(77)
	var replay := Replay.new()
	replay.setup_id = "test_open_field"
	replay.rng_seed = 77
	var ids := PackedInt32Array()
	for unit in original.units:
		if unit.team == 0 and ids.size() < 10:
			ids.append(unit.id)
	replay.record(MoveCommand.create(30, ids, Vector2(900, 100)))
	replay.record(MoveCommand.create(90, ids, Vector2(1500, 500)))
	for cmd in replay.commands:
		original.queue_command(cmd)
	for i in 300:
		original.step()

	var loaded := Replay.from_json(replay.to_json())
	assert_true(loaded != null, "replay parsed")
	var rerun := _make_world(loaded.rng_seed)
	for cmd in loaded.commands:
		rerun.queue_command(cmd)
	for i in 300:
		rerun.step()
	assert_eq(rerun.checksum(), original.checksum(), "replay checksum")
