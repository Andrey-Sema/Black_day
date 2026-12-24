extends "res://tests/sim/defense_scene_case.gd"
const Orders = preload("res://src/core/siege_live_orders.gd")
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _mouse(point: Vector2) -> void:
	var pixel := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.position = pixel
		event.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(event)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _travel(
	native: bool, expected: Array[PackedInt64Array], west := false
) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var wall := w.siege.fortress
	var gate := 60 if west else wall.gate_index
	var line := wall.ring.line_of(wall.segment(gate)) if west else wall.x
	var sign := -1.0 if west else 1.0
	var height := wall.segment(gate).center()
	var hero := w.get_squad(10)
	var outside := Vector2(line + sign * 98.25, height)
	var inside := Vector2(line - sign * 100.25, height)
	var crossed := 0
	var recorder := Recorder.new()
	var expected_orders := scene.replay.commands.size()
	var states: Array[PackedInt64Array] = []
	scene.selection.select_ids(PackedInt32Array([10]))
	if native:
		_mouse(outside)
		assert_eq(scene.replay.commands.size(), expected_orders, "closed gate fails closed")
		assert_eq(scene._campaign.notice, OrderReasons.SHUT)
		scene._campaign.notice = ""
	scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, gate))
	expected_orders += 1
	for t in range(1, 646):
		if t == 2:
			assert_true(wall.segment(gate).passable())
			if native:
				# Through the open gate to a place that is not in line with it (0.37.8).
				var aside := MoveCommand.create(
					t, PackedInt32Array([10]), outside + Vector2(sign * 100.0, 152.25)
				)
				var owner := scene.runner.live.owner
				assert_true(Orders._accepted(w, owner, Orders.encode(w, owner, aside)), "aside")
			_mouse(outside)
			expected_orders += 1
		if t == crossed + 1 and crossed > 0:
			_mouse(inside)
			expected_orders += 1
		if scene.replay.commands.size() != expected_orders:
			fail("gate crossing click declined at t%d (gate%d, x=%s)" % [t, gate, hero.anchor.x])
			break
		sim.start(1)
		sim.collect()
		await _frames(1)
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
		if crossed == 0 and (hero.anchor.x - line) * sign >= 60.0:
			crossed = t
			if native:
				scene._save_battle()
		var row := sim.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native and not expected.is_empty() and row != expected[t - 1]:
			var old := expected[t - 1]
			for i in mini(old.size(), row.size()):
				if row[i] != old[i]:
					fail("crossing mismatch t%d index%d A/B %d / %d" % [t, i, old[i], row[i]])
					break
			if row.size() != old.size():
				fail("crossing size difference at t%d" % t)
			break
		states.append(row)
		if crossed > 0 and (hero.anchor.x - line) * sign <= -70.0:
			print(
				"CROSS ",
				native,
				" gate ",
				gate,
				" exited t",
				crossed,
				" back t",
				t,
				" position ",
				hero.anchor,
				" exterior ",
				outside,
				" interior ",
				inside
			)
			break
	assert_true(crossed > 0, "captain reached the exterior")
	assert_true((hero.anchor.x - line) * sign < -65.0, "captain truly returned")
	assert_eq(expected_orders, 3)
	if native and crossed > 0:
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("crossing checkpoint missing")
		else:
			assert_eq(save.tick, crossed)
			var rebuilt := BattleSetup.from_replay(scene.db, save.replay)
			var next := SimRunner.new(rebuilt, false)
			assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
			assert_true(
				next.live.restore(
					rebuilt, crossed, BattleWitness.taken_orders(save.replay), save.checksum
				)
			)
			assert_true((rebuilt.get_squad(10).anchor.x - line) * sign > 0.0)
	scene.queue_free()
	await frames(2)
	return states


func test_real_gate_crossing() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var a := await _travel(false, [])
	var b := await _travel(true, a)
	assert_eq(a.size(), b.size())


func test_west_gate_roundtrip() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var a := await _travel(false, [], true)
	var b := await _travel(true, a, true)
	assert_eq(a.size(), b.size())
