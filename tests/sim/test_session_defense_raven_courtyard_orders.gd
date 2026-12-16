extends "res://tests/sim/defense_scene_case.gd"
## One existing Raven opening, through BattleOrders, BattleSession, worker and signed replay.
const Checked = preload("res://src/core/siege_checked_state.gd")
const SAVE := "native_courtyard_move_test"
const CHECKPOINT: int = 6
const STEPS: int = 120


func _click(ids: PackedInt32Array, point: Vector2, queued := false) -> bool:
	var planner: BattleOrders = scene.get("_orders")
	var cmd := planner.click(scene.world, ids, point, -1, queued)
	return cmd != null and scene._submit_order(cmd)


func _planned_points(ids: PackedInt32Array, close := false) -> Vector2:
	var anchor := scene.world.get_squad(ids[0]).anchor
	if close:
		return (anchor + Vector2(-35, 20)).round() + Vector2(0.25, 0.5)
	return (anchor + Vector2(-105, 28)).round() + Vector2(0.75, 0.25)


func _reject_with_prefix(world: SimWorld, owner: SiegeSession, group: PackedInt32Array) -> void:
	var before := owner.snapshot()
	var count := scene.replay.commands.size()
	var duplicate := PackedInt32Array([group[0], group[0]])
	assert_false(_click(duplicate, world.get_squad(group[0]).anchor - Vector2(50, 0), true))
	assert_true(before == owner.snapshot())
	assert_eq(scene.replay.commands.size(), count)


func _run(native: bool, same_tick: bool) -> Array[PackedInt64Array]:
	await _open(native)
	scene.ticker.paused = true
	scene._story.profile.name = SAVE
	var world := scene.world
	var runner := scene.runner
	if not native:
		world.native = null
		world.grid.target_mirror = null
		world.soldier_batch = null
	if native and runner.live == null:
		fail("Raven defense did not use the native owner")
		scene.queue_free()
		await frames(3)
		return []
	var first := PackedInt32Array([1, 2])
	var second := first if same_tick else PackedInt32Array([1])
	var target := _planned_points(first, true)
	if not same_tick:
		target = target.round()  # t1 group click from the covered QA case
	var after := _planned_points(second)
	var gen := runner.live.owner._generation if native else 1
	var recorder := Checked.new()
	var rows: Array[PackedInt64Array] = []
	for tick in range(1, STEPS + 1):
		if tick == 1:
			assert_true(_click(first, target))
		if tick == (1 if same_tick else 3):
			assert_true(_click(second, after, true))
			if native and same_tick:
				_reject_with_prefix(world, runner.live.owner, first)
		runner.start(1)
		runner.collect()
		await _frames(1)
		if world.tick != tick or world.cpp_failed:
			fail("courtyard owner stopped at t%d" % tick)
			break
		var row := runner.live.owner.snapshot() if native else recorder.capture(world, gen)
		row[1] = 1
		rows.append(row)
		if tick == CHECKPOINT:
			_check_pending(world, second)
			if native:
				_check_replay(gen, target, after, row, same_tick)
	if rows.size() == STEPS:
		for id in second:
			assert_eq(world.get_squad(id).order_queue.size(), 0)
		assert_true(world.get_squad(second[0]).anchor.distance_to(after) < 66.0)
	assert_eq(rows.size(), STEPS)
	scene.queue_free()
	await frames(3)
	return rows


func _check_pending(world: SimWorld, ids: PackedInt32Array) -> void:
	for id in ids:
		assert_eq(world.get_squad(id).order_queue.size(), 1)


func _check_replay(
	gen: int, first: Vector2, second: Vector2, row: PackedInt64Array, same_tick: bool
) -> void:
	scene._save_battle()
	var saved := BattleSave.read(BattleSave.story_path(SAVE))
	if saved == null or saved.replay.commands.size() != 2:
		fail("missing valid signed checkpoint or incorrect authored order count")
		return
	var initial := saved.replay.commands[0] as MoveCommand
	var queued := saved.replay.commands[1] as MoveCommand
	assert_true(initial != null and queued != null)
	if initial == null or queued == null:
		return
	assert_eq(initial.squad_ids, PackedInt32Array([1, 2]))
	assert_eq(initial.point, first)
	assert_eq(queued.point, second)
	assert_true(queued.queued)
	assert_eq(initial.queued_at, 0)
	assert_eq(queued.queued_at, 0 if same_tick else 2)
	if same_tick:
		assert_true(queued.queued_order > initial.queued_order)
	var world := BattleSetup.from_replay(scene.db, saved.replay)
	var resumed := SimRunner.new(world, false)
	if not resumed.begin_defense(scene._campaign.state, gen):
		fail("checkpoint world not admitted")
		return
	assert_true(
		resumed.live.restore(
			world, CHECKPOINT, BattleWitness.taken_orders(saved.replay), saved.checksum
		)
	)
	var actual := resumed.live.owner.snapshot()
	actual[1] = 1
	assert_true(actual == row)


func _compare(expected: Array[PackedInt64Array], actual: Array[PackedInt64Array]) -> void:
	assert_eq(expected.size(), actual.size())
	for i in mini(expected.size(), actual.size()):
		if expected[i] != actual[i]:
			fail("Raven courtyard mismatch at t%d" % (i + 1))
			return


func test_raven_group_then_fractional_shift_through_signed_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _run(false, false)
	_compare(expected, await _run(true, false))


func test_raven_fractional_group_and_shift_in_same_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _run(false, true)
	_compare(expected, await _run(true, true))
