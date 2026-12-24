extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const C = SiegeSession.Command


func _click(point: Vector2, queued: bool) -> void:
	var pixel := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = pixel
		mouse.pressed = pressed
		mouse.shift_pressed = queued
		if queued:
			Input.action_press(&"add_to_selection")
		var input := BattleSandboxInput.BattleInput.new(mouse)
		if queued:
			Input.action_release(&"add_to_selection")
		assert_eq(input.toggle_selection, queued)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _click_pair(
	native: bool, legacy_first: bool, expected: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ids := PackedInt32Array([10]) if legacy_first else PackedInt32Array([10, 11])
	scene.selection.select_ids(ids)
	var n := scene.replay.commands.size()
	assert_eq(w.tick, 0)
	if legacy_first:
		scene.call("_submit", MoveCommand.create(1, ids, Vector2(655, 730)))
	else:
		_click(Vector2(655.25, 730.5), false)
	_click(Vector2(574.75, 738.25), true)
	assert_eq(scene.replay.commands.size(), n + 2)
	assert_eq(w.tick, 0)
	if scene.replay.commands.size() != n + 2:
		fail("same-tick Shift click was refused")
		scene.queue_free()
		await frames(2)
		return []
	for i in 2:
		var order := scene.replay.commands[n + i] as MoveCommand
		assert_eq(order.tick, 1)
		assert_eq(order.queued_at, 0)
		assert_eq(order.queued_order, i)
		assert_eq(order.queued, i == 1)
	if native:
		_boundaries(sim)
	var recorder := Recorder.new()
	var results: Array[PackedInt64Array] = []
	for tick in range(1, 321):
		sim.start(1)
		sim.collect()
		await _frames(1)
		assert_eq(w.tick, tick)
		if native:
			assert_eq(w.cpp_ticks, tick)
			assert_false(w.cpp_failed)
		var state := sim.live.owner.snapshot() if native else recorder.capture(w, 1)
		state[1] = 1
		if not expected.is_empty() and state != expected[tick - 1]:
			var old := expected[tick - 1]
			for i in mini(old.size(), state.size()):
				if state[i] != old[i]:
					fail("batch t%d index%d A/B %d / %d" % [tick, i, old[i], state[i]])
					break
			if state.size() != old.size():
				fail("batch snapshot size at tick %d" % tick)
			break
		results.append(state)
		if tick == 1:
			for id in ids:
				assert_eq(w.get_squad(id).order_queue.size(), 1)
		if tick == 6 and native:
			scene._save_battle()
	assert_eq(results.size(), 320)
	if results.size() == 320:
		assert_eq(w.get_squad(10).order_queue.size(), 0)
		if native:
			assert_eq(sim.live.owner.frame().commands, 2)
			_restore(expected[5], sim)
	scene.queue_free()
	await frames(2)
	return results


func _boundaries(sim: SimRunner) -> void:
	var owner := sim.live.owner
	var unchanged := owner.snapshot()
	var coords := PackedFloat32Array([655.25, 730.5]).to_byte_array().to_int32_array()
	var move := PackedInt64Array([6, 0, C.LINE_MOVE, 1, coords[0], coords[1], 10, 0])
	var data := PackedInt64Array([C.SQUAD_BATCH, 1024])
	for i in 1024:
		data.append_array(move)
	assert_eq(owner._native.call(&"accepts", owner._generation, 1, data), true)
	data[1] = 1025
	data.append_array(move)
	assert_eq(owner._native.call(&"accepts", owner._generation, 1, data), false)
	var invalid := PackedInt64Array([C.SQUAD_BATCH, 2]) + move + move
	invalid[invalid.size() - 2] = 99999
	assert_eq(owner._native.call(&"accepts", owner._generation, 1, invalid), false)
	assert_true(owner.snapshot() == unchanged)
	assert_eq(owner.frame().commands, 0)


func _restore(expected: PackedInt64Array, sim: SimRunner) -> void:
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	if save == null:
		fail("batch checkpoint missing")
		return
	assert_eq(save.tick, 6)
	var restored := BattleSetup.from_replay(scene.db, save.replay)
	var next := SimRunner.new(restored, false)
	assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
	assert_true(
		next.live.restore(restored, 6, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_eq(next.live.owner.frame().commands, 2)
	assert_eq(restored.get_squad(10).order_queue.size(), 1)
	var actual := next.live.owner.snapshot()
	actual[1] = 1
	assert_true(actual == expected)


func test_two_same_tick_clicks_in_the_live_replay_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for legacy: bool in [false, true]:
		await _click_pair(true, legacy, await _click_pair(false, legacy, []))
