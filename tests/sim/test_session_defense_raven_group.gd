extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _exercise(
	native: bool, verb: String, expected: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ids := PackedInt32Array([10, 11]) if verb != "single" else PackedInt32Array([10])
	scene.selection.select_ids(ids)
	var planner: BattleOrders = scene.get("_orders")
	var orders := scene.replay.commands.size()
	var a := Vector2(655.25, 730.5)
	var b := Vector2(574.75, 738.25)
	var save_tick := 6
	var n := 112 if verb != "attack" else 35
	var gen := sim.live.owner._generation if native else 1
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t in range(1, n + 1):
		var cmd: SimCommand
		if t == 1 and verb != "attack":
			cmd = planner.click(w, ids, a, -1, false)
		if t == 2 and verb == "column":
			cmd = planner.action(w, ids, &"formation_column", false)
		if t == 2 and verb == "square":
			cmd = planner.action(w, ids, &"formation_square", false)
		if t == 2 and verb in ["attack", "queued_attack"]:
			cmd = planner.click(w, ids, w.get_squad(13).anchor, 13, verb == "queued_attack")
		if t == 3 and verb == "queued":
			cmd = planner.click(w, ids, b, -1, true)
		if cmd != null:
			scene.call("_submit", cmd)
			orders += 1
			if scene.replay.commands.size() != orders:
				fail("%s legal order refused at t%d: %s" % [verb, t, scene._campaign.notice])
				break
		sim.start(1)
		sim.collect()
		await _frames(1)
		assert_false(w.cpp_failed)
		if w.tick != t:
			fail("stop at t%d" % t)
			break
		var row := sim.live.owner.snapshot() if native else rec.capture(w, gen)
		row[1] = 1
		if native and not expected.is_empty() and row != expected[t - 1]:
			var old := expected[t - 1]
			for i in mini(old.size(), row.size()):
				if old[i] != row[i]:
					fail("%s t%d index%d A/B %d / %d" % [verb, t, i, old[i], row[i]])
					break
			if old.size() != row.size():
				fail("%s t%d size %d / %d" % [verb, t, old.size(), row.size()])
			break
		rows.append(row)
		if t == 4 and verb in ["queued", "queued_attack"]:
			for id in ids:
				assert_eq(w.get_squad(id).order_queue.size(), 1)
		if native and t == save_tick:
			scene._save_battle()
	if native and rows.size() == n:
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("no group checkpoint")
		else:
			var v := BattleSetup.from_replay(scene.db, save.replay)
			var resumed := SimRunner.new(v, false)
			assert_true(resumed.begin_defense(scene._campaign.state, gen))
			assert_true(
				resumed.live.restore(
					v, save_tick, BattleWitness.taken_orders(save.replay), save.checksum
				)
			)
			var row := resumed.live.owner.snapshot()
			row[1] = 1
			assert_true(row == expected[save_tick - 1])
	if verb == "queued" and rows.size() == n:
		assert_eq(w.get_squad(10).order_queue.size(), 0)
		assert_true(w.get_squad(10).anchor.distance_to(b) < 75)
	assert_eq(rows.size(), n)
	scene.queue_free()
	await frames(3)
	return rows


func test_fractional_group_and_queued_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for verb: String in [
		"single", "group", "queued", "attack", "queued_attack", "column", "square"
	]:
		await _exercise(true, verb, await _exercise(false, verb, []))
