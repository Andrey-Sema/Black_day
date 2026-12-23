extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")


func _raven_sortie(native: bool, expected: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var wall := w.siege.fortress
	var gate := wall.gate_index
	var hero := w.get_squad(10)
	var destination := Vector2(wall.x + 85.25, wall.segment(gate).center())
	var controls: BattleOrders = scene.get("_orders")
	var ids := PackedInt32Array([10])
	scene.selection.select_ids(ids)
	controls.action(w, ids, &"set_rally_point", false)
	var rally := (hero.anchor + Vector2(-107.25, 18.25)).round()
	assert_true(controls.click(w, ids, rally, -1, false) == null)
	controls.action(w, ids, &"sortie", false)
	var click := controls.click(w, ids, destination, -1, false)
	assert_true(click is SortieCommand)
	scene.call("_submit", click)
	assert_eq(scene.replay.commands.size(), 1)
	var waited := 0
	var face := wall.x - wall.half_width - hero.def.radius
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t in range(1, 1001):
		if t == 761:
			assert_false(wall.segment(gate).passable())
			scene.call("_submit", SiegeCommand.create(t, A.OPEN_GATE, gate))
			assert_eq(scene.replay.commands.size(), 2)
		sim.start(1)
		sim.collect()
		await _frames(1)
		if native and (w.cpp_failed or w.cpp_ticks != t):
			fail("stopped at waiting gate t%d" % t)
			break
		var hold := hero.order == SimSquad.Order.ATTACK_MOVE and hero.mode == SimSquad.Mode.HOLD
		if t < 761 and hold and hero.anchor.x >= face - 2 and hero.anchor.x < wall.x:
			waited += 1
		if t == 6:
			assert_eq(hero.order, SimSquad.Order.RETREAT)
			assert_eq(hero.order_queue.size(), 1)
			assert_eq(hero.order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)
			assert_true(hero.anchor.x < 595.0)
		if native and t == 6:
			scene._save_battle()
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native and (t > expected.size() or row != expected[t - 1]):
			var old := expected[t - 1] if t <= expected.size() else PackedInt64Array()
			fail(
				(
					"gate advance t%d %s"
					% [t, str(Trials.diff(old, row) if not old.is_empty() else {})]
				)
			)
			break
		rows.append(row)
		if hero.anchor.x > wall.x + 55:
			print("SORTIE ", native, " waiting=", waited, " crossed ", t, " pos ", hero.anchor)
			break
	assert_true(waited >= 20, "must preserve the pending advance next to a closed gate")
	assert_true(hero.anchor.x > wall.x + 55, "continue when the gate opens")
	if native and rows.size() == expected.size():
		var save := BattleSave.read(BattleSave.story_path(PROFILE))
		if save == null:
			fail("missing waiting order checkpoint")
		else:
			var rebuilt := BattleSetup.from_replay(scene.db, save.replay)
			var next := SimRunner.new(rebuilt, false)
			assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
			assert_true(
				next.live.restore(
					rebuilt, 6, BattleWitness.taken_orders(save.replay), save.checksum
				)
			)
			assert_eq(rebuilt.get_squad(10).order, SimSquad.Order.RETREAT)
			assert_eq(rebuilt.get_squad(10).order_queue.size(), 1)
			assert_eq(next.live.owner.frame().commands, 1)
	scene.queue_free()
	await frames(2)
	return rows


func test_sortie_has_one_journal_entry_and_two_real_legs() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var a := await _raven_sortie(false, [])
	var b := await _raven_sortie(true, a)
	assert_eq(a.size(), b.size())
