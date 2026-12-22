extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _advance_to(tick: int) -> void:
	scene.runner.start(tick - scene.world.tick)
	scene.runner.collect()
	await _frames(1)
	assert_eq(scene.world.tick, tick)


func _right_click(point: Vector2) -> void:
	var canvas := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = canvas
		mouse.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(mouse)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _move_down(
	native: bool, at: Vector2, expected: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ids := PackedInt32Array([5])
	scene.selection.select_ids(ids)
	scene.call("_submit", SiegeCommand.create(1, A.MOUNT, 10, ids))
	await _advance_to(510)
	var archers := w.get_squad(5)
	assert_eq(archers.wall_section, 10)
	assert_true(archers.members[0].z > 0)
	_right_click(at)
	assert_eq(scene.replay.commands.size(), 2)
	var command := scene.replay.commands.back() as MoveCommand
	if command == null:
		fail("native pointer route refused")
		scene.queue_free()
		await frames(2)
		return []
	assert_eq(command.tick, 511)
	var target := command.point
	assert_true(at.is_equal_approx(target))
	if at != at.round():
		assert_true(target != target.round())
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t: int in [511, 512, 515, 541, 575, 595]:
		await _advance_to(t)
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native and not expected.is_empty() and row != expected[rows.size()]:
			var old := expected[rows.size()]
			for i in mini(old.size(), row.size()):
				if old[i] != row[i]:
					fail("wall walk t%d slot%d A/B %d / %d" % [t, i, old[i], row[i]])
					break
			if old.size() != row.size():
				fail("wall walk t%d size %d / %d" % [t, old.size(), row.size()])
			break
		rows.append(row)
		assert_eq(archers.wall_section, -1)
		for member in archers.members:
			assert_eq(member.z, 0.0)
		if t == 515 and native:
			scene._save_battle()
	assert_eq(rows.size(), 6)
	if native and rows.size() == 6:
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("no descent checkpoint")
		else:
			var rebuilt := BattleSetup.from_replay(scene.db, save.replay)
			var next := SimRunner.new(rebuilt, false)
			assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
			assert_true(
				next.live.restore(
					rebuilt, 515, BattleWitness.taken_orders(save.replay), save.checksum
				)
			)
			assert_eq(rebuilt.get_squad(5).wall_section, -1)
			assert_eq(rebuilt.get_squad(5).order_point, target)
	scene.queue_free()
	await frames(2)
	return rows


func test_wall_mass_to_open_yard_with_native_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for point: Vector2 in [Vector2(620, 718), Vector2(620.125, 718.25)]:
		await _move_down(true, point, await _move_down(false, point, []))
