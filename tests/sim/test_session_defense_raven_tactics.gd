extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const ORDERS := {
	1: &"stance_aggressive",
	2: &"formation_loose",
	37: &"stance_defensive",
	57: &"formation_tight",
	91: &"stance_hold",
}


func _tactics(native: bool, expected: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var planner: BattleOrders = scene.get("_orders")
	var ids := PackedInt32Array([2, 4])
	assert_true(planner.action(w, ids, &"formation_turtle", false) == null)
	var counter := scene.replay.commands.size()
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t in range(1, 171):
		if ORDERS.has(t):
			scene.selection.select_ids(ids)
			var key: StringName = ORDERS[t]
			var cmd := planner.action(w, ids, key, false)
			if cmd == null:
				fail("script did not find available tactical control " + str(key))
				break
			scene.call("_submit", cmd)
			counter += 1
			if scene.replay.commands.size() != counter:
				fail("tactical control denied " + str(key))
				break
		sim.start(1)
		sim.collect()
		await _frames(1)
		assert_eq(w.tick, t)
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
		var result := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		result[1] = 1
		if native and not expected.is_empty() and expected[t - 1] != result:
			var old := expected[t - 1]
			for i in mini(result.size(), old.size()):
				if result[i] != old[i]:
					fail("tactics t%d slot%d A/B %d / %d" % [t, i, old[i], result[i]])
					break
			if result.size() != old.size():
				fail("tactics snapshot length at t%d" % t)
			break
		rows.append(result)
		if t == 4:
			assert_eq(w.get_squad(2).formation, FormationDef.Kind.LOOSE)
			assert_eq(w.get_squad(2).stance, SimSquad.Stance.AGGRESSIVE)
		if t == 58:
			assert_eq(w.get_squad(2).formation, FormationDef.Kind.TIGHT)
			assert_eq(w.get_squad(2).stance, SimSquad.Stance.DEFENSIVE)
		if t == 92:
			assert_eq(w.get_squad(2).stance, SimSquad.Stance.HOLD_GROUND)
			if native:
				scene._save_battle()
	assert_eq(rows.size(), 170)
	if native and rows.size() == 170:
		_restore_tactics(sim, expected[91])
	scene.queue_free()
	await frames(2)
	return rows


func _restore_tactics(sim: SimRunner, expected: PackedInt64Array) -> void:
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	if save == null:
		fail("no tactics checkpoint")
		return
	assert_eq(save.tick, 92)
	var v := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(v, false)
	assert_true(runner.begin_defense(scene._campaign.state, sim.live.owner._generation))
	assert_true(
		runner.live.restore(v, save.tick, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_eq(v.get_squad(2).stance, SimSquad.Stance.HOLD_GROUND)
	assert_eq(v.get_squad(2).formation, FormationDef.Kind.TIGHT)
	assert_eq(runner.live.owner.frame().commands, ORDERS.size())
	var snap := runner.live.owner.snapshot()
	snap[1] = 1
	assert_true(snap == expected)


func test_stance_and_formation_controls() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _tactics(true, await _tactics(false, []))
