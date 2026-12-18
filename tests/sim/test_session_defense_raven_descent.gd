extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _advance_to(tick: int) -> void:
	scene.runner.start(tick - scene.world.tick)
	scene.runner.collect()
	await _frames(1)
	assert_eq(scene.world.tick, tick)


func _move_down(native: bool, expected: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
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
	await _advance_to(365)
	var archers := w.get_squad(5)
	assert_eq(archers.wall_section, 10)
	assert_true(archers.members[0].z > 0)
	var target := Vector2(620, 718)
	var planner: BattleOrders = scene.get("_orders")
	scene.call("_submit", planner.click(w, ids, target, -1, false))
	assert_eq(scene.replay.commands.size(), 2)
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t: int in [366, 367, 370, 396, 430, 450]:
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
		if t == 370 and native:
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
					rebuilt, 370, BattleWitness.taken_orders(save.replay), save.checksum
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
	await _move_down(true, await _move_down(false, []))
