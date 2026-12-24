extends "res://tests/sim/defense_scene_case.gd"
## Player closure during a real enemy crossing is an accepted order with a warning.
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const MSG := "Gate passage occupied"
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _advance_to(tick: int) -> void:
	scene.runner.start(tick - scene.world.tick)
	scene.runner.collect()
	await _frames(1)
	assert_eq(scene.world.tick, tick)


func _crossing(native: bool) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var sim := scene.runner
	var count := scene.replay.commands.size()
	scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, 9))
	await _advance_to(1)
	scene.call("_submit", SiegeCommand.create(2, A.OPEN_GATE, 60))
	await _advance_to(2)
	var gate := w.siege.fortress.segment(60)
	# Whenever the wave comes to the gate: the tick moves with the balance.
	await _advance_to(600)
	while w.tick < 2400 and not w.siege.fortress.occupied(gate, w.units):
		await _advance_to(w.tick + 20)
	var met := w.tick
	assert_true(gate.passable())
	assert_true(w.siege.fortress.occupied(gate, w.units))
	assert_true(MSG not in w.siege.warning_log)
	scene.call("_submit", SiegeCommand.create(met + 1, A.CLOSE_GATE, 60))
	assert_eq(scene.replay.commands.size(), count + 3)
	var recorder := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for at: int in [met + 1, met + 4, met + 8, met + 9, met + 44]:
		if at == met + 9:
			scene.call("_submit", SiegeCommand.create(at, A.OPEN_GATE, 60))
		await _advance_to(at)
		assert_true(gate.passable())
		if at == met + 1:
			assert_eq(w.siege.warning_log.count(MSG), 1)
			await _frames(3)
			assert_eq(w.siege.warning_log.count(MSG), 1)
		if native:
			assert_eq(w.cpp_ticks, at)
			assert_false(w.cpp_failed)
			var data := sim.live.owner.snapshot()
			data[1] = 1
			rows.append(data)
		else:
			rows.append(recorder.capture(w, 1))
	assert_eq(scene.replay.commands.size(), count + 4)
	if native:
		scene._save_battle()
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("no occupied-gate journal")
		else:
			var rebuilt := BattleSetup.from_replay(scene.db, save.replay)
			var next := SimRunner.new(rebuilt, false)
			if not next.begin_defense(scene._campaign.state, sim.live.owner._generation):
				fail("occupied gate replay refused")
			else:
				var orders := BattleWitness.taken_orders(save.replay)
				assert_true(next.live.restore(rebuilt, met + 44, orders, save.checksum))
				assert_true(next.live.enable_display(rebuilt))
				assert_true(next.live.take_display(rebuilt).is_empty())
				assert_true(MSG not in rebuilt.siege.warning_log)
				assert_true(rebuilt.siege.fortress.segment(60).passable())
	scene.queue_free()
	await frames(2)
	return rows


func test_occupied_gate_warns_once_without_geometry_change() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var a := await _crossing(false)
	var b := await _crossing(true)
	assert_eq(a.size(), 5)
	assert_eq(b.size(), 5)
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			fail("passage state differs at checkpoint %d" % i)
