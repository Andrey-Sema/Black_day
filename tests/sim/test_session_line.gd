extends TestCase
## Ordinary real commands, alternating a projected view with an independent replay.
const Rec = preload("res://src/core/siege_checked_state.gd")
const GEN := 3151
var _runner: SimRunner
var _ref: SimWorld
var _capture := Rec.new()


func _setup(seed_value: int) -> bool:
	var db := GameDB.load_default(20)
	var saved := StoryProfile.new()
	saved.completed.append(db.story.start)
	var state := saved.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	assert_true(CampaignBattle.begin(state, false))
	var setup := CampaignBattle.scenario(state, db)
	_ref = BattleSetup.from_replay(db, setup)
	_ref.native = null
	_ref.soldier_batch = null
	_ref.grid.target_mirror = null
	_runner = SimRunner.new(BattleSetup.from_replay(db, setup), false)
	var admitted := _runner.begin_assault(state, GEN)
	assert_eq(admitted, NativeBridge.enabled and NativeBridge.available())
	return admitted


func _same(tick: int) -> bool:
	var a := _runner.live.owner.snapshot()
	var b := _capture.capture(_ref, GEN)
	if a != b:
		for j in mini(a.size(), b.size()):
			if a[j] != b[j]:
				fail("t%d [%d] cpp:%d gd:%d" % [tick, j, a[j], b[j]])
				return false
		fail("t%d sizes %d/%d" % [tick, a.size(), b.size()])
		return false
	return true


func _play(command: MoveCommand, ticks: int) -> bool:
	if not _runner.queue_command(command) or not _ref.queue_command(command):
		fail("rejected %s t%d" % [command.get_kind(), command.tick])
		return false
	for n in ticks:
		_ref.step()
		_runner.start(1)
		_runner.collect()
		if _runner.world.tick != _ref.tick or not _same(_ref.tick):
			return false
		for id in command.squad_ids:
			var actual := _runner.world.get_squad(id)
			var expected := _ref.get_squad(id)
			if expected.order == SimSquad.Order.NONE or not expected.is_alive():
				continue
			if (
				actual.order != expected.order
				or actual.order_point != expected.order_point
				or actual.order_facing != expected.order_facing
				or actual.order_prioritize_keep != expected.order_prioritize_keep
			):
				fail(
					(
						"s%d t%d %s/%s face %s/%s"
						% [
							id,
							_ref.tick,
							actual.order_point,
							expected.order_point,
							actual.order_facing,
							expected.order_facing
						]
					)
				)
				return false
	return true


func test_single_squad_exact_pointer_and_late_redirect() -> void:
	if not _setup(71):
		return
	var first := _ref.allied_squads(1)[0]
	var ids := PackedInt32Array([first.id])
	var p := first.anchor + Vector2(-147.375, 67.625)
	if not _play(MoveCommand.create(1, ids, p), 43):
		return
	assert_true(_play(AttackMoveCommand.create(44, ids, p + Vector2(-73.5, 51.125)), 132))


func test_unsorted_selection_keep_and_edge() -> void:
	if not _setup(1785):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[4].id, army[0].id, army[2].id])
	if not _play(MoveCommand.create(1, ids, _ref.bounds.end - Vector2(0.125, 1.25)), 57):
		return
	assert_true(
		_play(AttackMoveCommand.create(58, ids, _ref.siege.keep.point + Vector2(1.5, 2.25)), 241)
	)


func test_orders_rejected_before_clock_event_roster_or_replay_queue() -> void:
	if not _setup(71):
		return
	var id := _ref.allied_squads(1)[0].id
	var ids := PackedInt32Array([id])
	var p := Vector2(1500.5, 260.75)
	var before := _runner.live.owner.snapshot()
	for cmd: SimCommand in [
		MoveCommand.create(1, ids, p, FormationPlan.Arrangement.LINE, true),
		MoveCommand.create(1, ids, p, FormationPlan.Arrangement.SQUARE),
		MoveCommand.create(1, PackedInt32Array([id, id]), p),
		MoveCommand.create(1, PackedInt32Array([id, _ref.allied_squads(0)[0].id]), p),
		MoveCommand.create(1, PackedInt32Array([id, 50000]), p),
		AttackMoveCommand.create(1, ids, Vector2.INF),
	]:
		assert_false(_runner.queue_command(cmd))
		assert_eq(_runner.world._pending.size(), 0)
		assert_eq(_runner.live._packet.size(), 0)
		assert_true(_runner.live.owner.snapshot() == before)
	var op := SiegeSession.Command.LINE_MOVE
	for bad: Array in [
		[op, 1, 0x7fc00000, 0, id, 0],
		[op, 1, 0, 0, id, 2],
		[op, 2, 0, 0, id, 1],
		[op, 2, 0, 0, id, 1, id, 1],
	]:
		var owner := _runner.live.owner
		assert_eq(owner._native.call(&"accepts", GEN, 1, PackedInt64Array(bad)), false)
		assert_true(owner.snapshot() == before)
	assert_true(_play(MoveCommand.create(1, ids, p), 10))


func test_column_and_wrapped_line_on_every_assault_squad() -> void:
	if not _setup(71):
		return
	var ids := PackedInt32Array()
	for s in _ref.allied_squads(1):
		ids.append(s.id)
	var point := FormationPlan.center_of(_ref.allied_squads(1))
	if not _play(MoveCommand.create(1, ids, point, FormationPlan.Arrangement.COLUMN), 60):
		return
	assert_true(_play(MoveCommand.create(61, ids, Vector2(point.x - 215.25781, point.y)), 68))
