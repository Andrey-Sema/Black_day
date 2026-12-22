extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _machine_click(machine: SiegeMachine) -> void:
	var pixel := scene.get_global_transform_with_canvas() * SiegeView.machine_position(machine)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_RIGHT
		event.position = pixel
		event.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(event)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _carried(native: bool, expected: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var runner := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var recorder := Recorder.new()
	var checks: Array[PackedInt64Array] = []
	var old_orders := scene.replay.commands.size()
	var assert_until := 85
	var start := w.get_squad(10).anchor
	for t in range(1, assert_until + 1):
		if t == 2:
			var machine := w.siege.get_machine(6)
			assert_true(machine != null and machine.carried() and machine.bearers == 14)
			scene.call("_center_map", machine.pos)
			await _frames(1)
			scene.selection.select_ids(PackedInt32Array([10]))
			_machine_click(machine)
			assert_eq(scene.replay.commands.size(), old_orders + 1, "real machine click")
			if scene.replay.commands.size() != old_orders + 1:
				break
		runner.start(1)
		runner.collect()
		await _frames(1)
		var row := runner.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != expected[t - 1]:
				var old := expected[t - 1]
				for i in mini(old.size(), row.size()):
					if row[i] != old[i]:
						fail(
							"carried click parity t%d index%d A/B %d / %d" % [t, i, old[i], row[i]]
						)
						break
				if row.size() != old.size():
					fail("carried click size differs at t%d" % t)
				break
		checks.append(row)
		if t == 2:
			var hero := w.get_squad(10)
			assert_eq(hero.order_target_id, 14)
			var command := scene.replay.commands.back() as SiegeCommand
			assert_true(
				command != null and command.operation == A.ATTACK_ENGINE and command.target == 6
			)
	if checks.size() == assert_until:
		assert_true(
			w.get_squad(10).anchor.distance_to(start) > 20.0, "captain moves to attack crew"
		)
		assert_eq(
			w.siege.get_machine(6).hp,
			w.siege.get_machine(6).max_hp,
			"shouldered ladder cannot be hit"
		)
	print("CARRY END ", native, " ", checks.size(), " live ticks")
	scene.queue_free()
	await _frames(2)
	return checks


func _restore_exact(w: SimWorld) -> void:
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	assert_true(save != null)
	if save == null:
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var recreated := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(recreated, false)
	var gen := scene.runner.live.owner._generation
	assert_true(runner.begin_defense(scene._campaign.state, gen))
	assert_true(
		runner.live.restore(
			recreated, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		)
	)
	assert_eq(recreated.cpp_ticks, w.tick)
	assert_true(
		runner.live.owner.snapshot() == scene.runner.live.owner.snapshot(), "restored state"
	)
	assert_true(runner.live.enable_display(recreated))
	assert_true(runner.live.take_display(recreated).is_empty())


static func _set_down(ladder: SiegeMachine) -> bool:
	return ladder != null and ladder.active() and not ladder.carried()


func _landed(
	native: bool, expected: Array[PackedInt64Array], sidearm := false
) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var runner := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var recorder := Recorder.new()
	var checks: Array[PackedInt64Array] = []
	var first_hp := 0
	var weapon_from_post := 0
	var click := 0
	var last_tick := 1240 if sidearm else 1270
	for t in range(1, last_tick + 1):
		if t == 2:
			scene.call("_submit", SiegeCommand.create(t, A.MOUNT, 8, PackedInt32Array([5])))
		if click == 0 and _set_down(w.siege.get_machine(7)):
			click = t
			var ladder := w.siege.get_machine(7)
			assert_true(ladder != null and ladder.active() and not ladder.carried())
			assert_true(w.get_squad(5).occupies_wall(ladder.target_section))
			first_hp = ladder.hp
			scene.call("_center_map", ladder.pos)
			await _frames(1)
			scene.selection.select_ids(PackedInt32Array([5]))
			var n := scene.replay.commands.size()
			_machine_click(ladder)
			assert_eq(scene.replay.commands.size(), n + 1, "landed ladder through pointer")
			if scene.replay.commands.size() != n + 1:
				break
		if click > 0 and t == click + 1 and sidearm:
			var planner: BattleOrders = scene.get("_orders")
			scene.call(
				"_submit", planner.action(w, PackedInt32Array([5]), &"fire_hold_fire", false)
			)
		runner.start(1)
		var events := runner.collect()
		if native:
			events.append_array(runner.live.take_display(w))
		await _frames(1)
		if click > 0:
			var ladder := w.siege.get_machine(7)
			for event: SimEvent in events:
				var source := w.get_unit(event.source_id)
				var weapon := SimEvent.Type.SWING if sidearm else SimEvent.Type.FIRE
				if source != null and source.squad_id == 5 and event.type == weapon:
					if event.to == ladder.pos and event.source_z > 0:
						weapon_from_post += 1
		var row := runner.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != expected[t - 1]:
				var before := expected[t - 1]
				for i in mini(before.size(), row.size()):
					if before[i] != row[i]:
						fail(
							(
								"landed ladder mismatch t%d index%d A/B %d / %d"
								% [t, i, before[i], row[i]]
							)
						)
						break
				if row.size() != before.size():
					fail(
						(
							"landed ladder size difference at t%d: A %d B %d"
							% [t, before.size(), row.size()]
						)
					)
				break
		checks.append(row)
	if checks.size() == last_tick:
		assert_true(weapon_from_post > 0)
		assert_true(w.siege.get_machine(7).hp < first_hp and first_hp > 0)
		if native:
			assert_eq(scene.replay.commands.size(), 3 if sidearm else 2)
			_restore_exact(w)
			var n := scene.replay.commands.size()
			assert_false(w.siege.get_machine(5).active())
			scene.call(
				"_submit",
				SiegeCommand.create(w.tick + 1, A.ATTACK_ENGINE, 5, PackedInt32Array([5]))
			)
			assert_eq(scene.replay.commands.size(), n, "spent target is not re-admitted")
	print(
		"LADDER WORK ",
		native,
		" ",
		checks.size(),
		" shots ",
		weapon_from_post,
		" HP ",
		w.siege.get_machine(7).hp
	)
	scene.queue_free()
	await _frames(2)
	return checks
