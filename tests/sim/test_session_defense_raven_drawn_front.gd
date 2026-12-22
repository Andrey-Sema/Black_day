extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")


func _drag(a: Vector2, b: Vector2, queued: bool) -> void:
	for press: bool in [true, false]:
		var p := a if press else b
		var viewport := scene.get_global_transform_with_canvas() * BattleSpace.project(p)
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.position = viewport
		event.pressed = press
		event.shift_pressed = queued
		if queued:
			Input.action_press(&"add_to_selection")
		var input := BattleSandboxInput.BattleInput.new(event)
		if queued:
			Input.action_release(&"add_to_selection")
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _draw_case(native: bool, expected: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ids := PackedInt32Array([2, 4])
	scene.selection.select_ids(ids)
	var first := w.get_squad(2)
	var old_width := first.files()
	_drag(Vector2(638.25, 617.5), Vector2(664.5, 766.25), false)
	_drag(Vector2(553.75, 701.125), Vector2(593.125, 805.25), true)
	assert_eq(scene.replay.commands.size(), 2)
	if scene.replay.commands.size() != 2:
		fail("drawn line input refused")
		scene.queue_free()
		await frames(2)
		return []
	for idx in 2:
		var cmd := scene.replay.commands[idx] as FormLineCommand
		assert_true(cmd != null)
		assert_true(cmd.resize)
		assert_eq(cmd.queued, idx == 1)
		assert_eq(cmd.tick, 1)
		assert_eq(cmd.queued_order, idx)
	var active := 0
	var future := 0
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	var applied_queued := false
	for t in range(1, 701):
		sim.start(1)
		sim.collect()
		await _frames(1)
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
		var state := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		state[1] = 1
		if native and not expected.is_empty() and expected[t - 1] != state:
			fail("formation t%d %s" % [t, str(Trials.diff(expected[t - 1], state))])
			break
		rows.append(state)
		if t == 1:
			active = first.front_files
			assert_true(active > 0 and active != old_width, "first width must actually change")
			assert_eq(first.order_queue.size(), 1)
			future = first.order_queue[0].front_files
			assert_true(future > 0 and future != active, "queued width must differ")
			print(
				"DRAW PLAN ",
				native,
				" from ",
				first.anchor,
				" goal ",
				first.order_point,
				" width ",
				active,
				" next ",
				future
			)
		if first.front_files == future and t > 1 and not applied_queued:
			applied_queued = true
			print("DRAW ", native, " t", t, " active=", active, " queued=", future)
		if native and t == 6:
			scene._save_battle()
	assert_eq(rows.size(), 700)
	assert_true(applied_queued, "second draw must promote")
	print(
		"DRAW END ",
		native,
		" ",
		first.anchor,
		" to ",
		first.order_point,
		" order ",
		first.order,
		" queued ",
		first.order_queue.size()
	)
	if native and rows.size() == 700:
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("no drawn frontline checkpoint")
		else:
			var restored := BattleSetup.from_replay(scene.db, save.replay)
			var replay_sim := SimRunner.new(restored, false)
			assert_true(replay_sim.begin_defense(scene._campaign.state, sim.live.owner._generation))
			assert_true(
				replay_sim.live.restore(
					restored, 6, BattleWitness.taken_orders(save.replay), save.checksum
				)
			)
			assert_eq(restored.get_squad(2).front_files, active)
			assert_eq(restored.get_squad(2).order_queue[0].front_files, future)
			assert_eq(replay_sim.live.owner.frame().commands, 2)
	scene.queue_free()
	await frames(2)
	return rows


func test_drag_two_frontages_same_tick_resize_and_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _draw_case(true, await _draw_case(false, []))
