extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Trials = preload("res://tools/siege_baseline/defense_trials.gd")
const FIRE: Dictionary[int, StringName] = {
	1: &"fire_hold_fire", 1040: &"fire_volley", 1120: &"fire_at_will"
}
const FORM := {
	1: SimSquad.FireMode.HOLD_FIRE, 1040: SimSquad.FireMode.VOLLEY, 1120: SimSquad.FireMode.AT_WILL
}


func _shots(native: bool, expected: Array[Dictionary]) -> Array[Dictionary]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var ids := PackedInt32Array([10])
	for s: SimSquad in w.squads:
		if s.team == 0 and s.def.is_ranged():
			ids.append(s.id)
	assert_true(ids.size() > 1)
	assert_true(5 in ids)
	scene.selection.select_ids(ids)
	var planner: BattleOrders = scene.get("_orders")
	var counter := scene.replay.commands.size()
	var rows: Array[Dictionary] = []
	var rec := Recorder.new()
	var selected_shots := 0
	var volleys := 0
	var climbed := false
	for t in range(1, 1331):
		if t in FIRE:
			var cmd := planner.action(w, ids, FIRE[t], false)
			scene.call("_submit", cmd)
			counter += 1
			if scene.replay.commands.size() != counter:
				fail("group fire order refused t%d" % t)
				break
		if t == 2:
			scene.call("_submit", SiegeCommand.create(t, A.MOUNT, 10, PackedInt32Array([5])))
			counter += 1
		sim.start(1)
		var events := sim.collect()
		if native:
			events.append_array(sim.live.take_display(w))
		var fired: Array[Array] = []
		for event: SimEvent in events:
			if event.type != SimEvent.Type.FIRE or event.source_team != 0:
				continue
			fired.append([event.type, event.source_id, event.target_id, event.from, event.to])
			var body := w.get_unit(event.source_id)
			if body != null and body.squad_id in ids:
				assert_true(t >= 1040, "no group member should shoot while holding")
				selected_shots += 1
				if t < 1120:
					volleys += 1
		await _frames(1)
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
		if t in FORM:
			for id in ids:
				var s := w.get_squad(id)
				assert_eq(s.fire_mode, FORM[t] if s.def.is_ranged() else SimSquad.FireMode.AT_WILL)
		var state := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		state[1] = 1
		if (
			native
			and not expected.is_empty()
			and (state != expected[t - 1].state or fired != expected[t - 1].fired)
		):
			fail(
				(
					"group fire mismatch at tick %d (%s); %s"
					% [
						t,
						str(fired),
						str(Trials.diff(expected[t - 1].state as PackedInt64Array, state))
					]
				)
			)
			break
		rows.append({"state": state, "fired": fired})
		if t % 10 == 0:
			for foe in w.allied_squads(1):
				climbed = climbed or (foe.wall_section >= 0 and foe.members[0].z == 80.0)
		if t == 1210 and native:
			scene._save_battle()
	print(
		"GUNS ",
		native,
		" selected ",
		ids,
		" shots ",
		selected_shots,
		" volley shots ",
		volleys,
		" t ",
		w.tick
	)
	assert_eq(rows.size(), 1330)
	var s := w.get_squad(5)
	if rows.size() == 1330:
		assert_true(climbed, "the enemy reaches the wall walk meanwhile")
		assert_eq(s.wall_section, 10)
		assert_true(
			selected_shots > 0, "fixture must exercise real group projectiles after release"
		)
		if native:
			assert_eq(sim.live.owner.frame().commands, counter)
			_restore_fire(sim, expected[1209].state as PackedInt64Array)
	scene.queue_free()
	await frames(2)
	return rows


func _restore_fire(sim: SimRunner, expected: PackedInt64Array) -> void:
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	if save == null:
		fail("mixed fire checkpoint missing")
		return
	assert_eq(save.tick, 1210)
	var world := BattleSetup.from_replay(scene.db, save.replay)
	var next := SimRunner.new(world, false)
	assert_true(next.begin_defense(scene._campaign.state, sim.live.owner._generation))
	assert_true(
		next.live.restore(world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_true(next.live.enable_display(world))
	assert_true(next.live.take_display(world).is_empty())
	var row := next.live.owner.snapshot()
	row[1] = 1
	assert_true(expected == row)
	assert_eq(next.live.owner.frame().commands, 4)


func test_mixed_selection_fire_orders_and_real_shots() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _shots(true, await _shots(false, []))
