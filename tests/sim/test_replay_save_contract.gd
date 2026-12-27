extends TestCase
## Signed saves are still data: a signature does not prove the command journal is valid.

const PATH := "user://test-replay-save-contract.json"
var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func after_each() -> void:
	BattleSave.remove(PATH)


func _save_fields(world: SimWorld, replay: Replay) -> Dictionary:
	assert_eq(BattleSave.write(world, replay, 1, "", "", PATH), OK)
	var outer: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(PATH))
	return DataConvert.parse_json(str(outer["payload"])) as Dictionary


func _signed(fields: Dictionary) -> void:
	var payload := JSON.stringify(fields)
	var text := JSON.stringify({"payload": payload, "seal": Seal.signature_of(payload)})
	assert_eq(SaveJournal.write(PATH, text), OK)


func test_save_envelope_never_clamps_a_bad_tick_or_scenario() -> void:
	var replay := BattleSetup.commander_replay(77, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	var fields := _save_fields(world, replay)
	var wrong: Array[Dictionary] = [
		{"tick": -1},
		{"tick": 0.5},
		{"tick": "0"},
		{"scenario": -1},
		{"scenario": 6},
		{"scenario": 1.5},
		{"scenario": "1"},
		{"checksum": ""}
	]
	for row: Dictionary in wrong:
		var invalid := fields.merged(row, true)
		_signed(invalid)
		assert_true(BattleSave.read(PATH) == null, "bad field %s" % [row])
	_signed(fields)
	assert_true(BattleSave.read(PATH) != null, "current writer's envelope")


func test_duplicate_half_stamped_and_future_orders_are_unreadable() -> void:
	var replay := BattleSetup.commander_replay(77, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	var ids := PackedInt32Array([world.squads[0].id])
	for i in 2:
		var move := MoveCommand.create(i + 1, ids, world.bounds.get_center())
		assert_true(world.queue_command(move))
		replay.record(move)
	var fields := _save_fields(world, replay)
	var bad_rows: Array[Dictionary] = [
		{"order": 0}, {"order": -1}, {"order": 1.5}, {"at": 1}, {"at": 0.5}, {"tick": 0}
	]
	for change: Dictionary in bad_rows:
		var invalid := fields.duplicate(true)
		var source: Dictionary = invalid["replay"]
		var commands: Array = source["commands"]
		commands[1] = (commands[1] as Dictionary).merged(change, true)
		_signed(invalid)
		assert_true(BattleSave.read(PATH) == null, "bad order %s" % [change])
	var incomplete := fields.duplicate(true)
	var source: Dictionary = incomplete["replay"]
	var commands: Array = source["commands"]
	var row: Dictionary = commands[1]
	row.erase("order")
	_signed(incomplete)
	assert_true(BattleSave.read(PATH) == null, "half a queue stamp")
	_signed(fields)
	assert_true(BattleSave.read(PATH) != null, "two real pending orders")


func test_a_rejected_recorded_order_is_not_a_successful_restore() -> void:
	var replay := BattleSetup.commander_replay(99, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	var move := MoveCommand.create(1, PackedInt32Array(), world.bounds.get_center())
	move.queued_at = 0
	move.queued_order = 0
	replay.record(move)
	assert_eq(BattleSave.write(world, replay, 1, "", "", PATH), OK)
	var save := BattleSave.read(PATH)
	assert_true(save != null, "a known kind requires actual world validation")
	if save == null:
		return
	var candidate := BattleSetup.from_replay(_db, save.replay)
	assert_false(save.fast_forward(candidate), "the allegedly accepted order was rejected")


func test_a_recorder_can_have_deferred_unstamped_commands() -> void:
	var replay := BattleSetup.commander_replay(99, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	# The background runner may hold an input that has not reached the simulation yet.
	var command := MoveCommand.create(
		1, PackedInt32Array([world.squads[0].id]), world.bounds.get_center()
	)
	replay.record(command)
	assert_eq(BattleSave.write(world, replay, 1, "", "", PATH), OK)
	var save := BattleSave.read(PATH)
	assert_true(save != null, "the pending command has no accepted timestamp")
	if save == null:
		return
	assert_eq(save.replay.commands[0].queued_at, -1)
	assert_true(save.fast_forward(BattleSetup.from_replay(_db, save.replay)))


func test_a_bad_replay_container_or_unknown_command_is_rejected_quietly() -> void:
	var replay := BattleSetup.commander_replay(77, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	var fields := _save_fields(world, replay)
	var bad: Array[Dictionary] = [
		{"commands": {}},
		{"commands": [{"type": "unknown_command", "tick": 1}]},
		{"commands": ["not a command"]},
		{"setup": []},
		{"seed": "77"},
		{"seed": 77.5}
	]
	for change: Dictionary in bad:
		var invalid := fields.duplicate(true)
		invalid["replay"] = (invalid["replay"] as Dictionary).merged(change, true)
		_signed(invalid)
		assert_true(BattleSave.read(PATH) == null, "malformed nested replay %s" % [change])
	for key: String in ["commands", "setup", "seed"]:
		var invalid := fields.duplicate(true)
		var packet: Dictionary = invalid["replay"]
		packet.erase(key)
		_signed(invalid)
		assert_true(BattleSave.read(PATH) == null, "missing replay field %s" % key)


func test_record_insertion_order_is_not_the_acceptance_order() -> void:
	var replay := BattleSetup.commander_replay(77, 0, 0)
	var world := BattleSetup.from_replay(_db, replay)
	var ids := PackedInt32Array([world.squads[0].id])
	var first := MoveCommand.create(1, ids, world.bounds.get_center())
	var second := MoveCommand.create(2, ids, world.bounds.get_center() + Vector2(50.0, 0.0))
	assert_true(world.queue_command(first))
	assert_true(world.queue_command(second))
	replay.record(second)
	replay.record(first)
	var fields := _save_fields(world, replay)
	var saved := BattleSave.read(PATH)
	assert_true(saved != null, "the recorder need not have inserted by acceptance order")
	if saved == null:
		return
	var candidate := BattleSetup.from_replay(_db, saved.replay)
	assert_true(saved.fast_forward(candidate), "restores by stamp, not record insertion")
	assert_eq(saved.replay.commands[0].queued_order, 1, "the signed sequence is preserved")
	assert_eq(saved.replay.commands[1].queued_order, 0)
	var packet: Dictionary = fields["replay"]
	var rows: Array = packet["commands"]
	var row: Dictionary = rows[0]
	row["at"] = 1
	fields["tick"] = 1
	# Acceptance order reversed in time is distinguishable from insertion order.
	row = rows[1]
	row["at"] = 1
	row["tick"] = 2
	(rows[0] as Dictionary)["at"] = 0
	_signed(fields)
	assert_true(BattleSave.read(PATH) == null, "accepted chronology cannot run backwards")
