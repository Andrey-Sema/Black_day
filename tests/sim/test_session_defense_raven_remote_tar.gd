extends "res://tests/sim/raven_hardware_case.gd"

const SQUAD := 10
const TARGET := 13
const INVALID := 12
const IGNITED := 119
const END := 140


func _pick_gate(wall: SiegeFortress, _west: bool) -> SiegeSegment:
	return wall.segment(16)


func test_remote_tar_approach_and_repeated_hud_clicks() -> void:
	var expected := await _approach_tar(false, [])
	assert_eq(expected.size(), END)
	if expected.size() != END or not NativeBridge.enabled or not NativeBridge.available():
		return
	var actual := await _approach_tar(true, expected)
	assert_eq(actual.size(), END)


func _light(section: int) -> void:
	var panel := scene._hud.siege_panel
	panel.choose_section(section)
	await _frames(1)
	var button := panel._buttons[A.IGNITE_TRAP]
	assert_false(button.disabled)
	if not button.disabled:
		button.pressed.emit()
	await _frames(1)


func _reject_wrong_target(sim: SimRunner, native: bool) -> void:
	var panel := scene._hud.siege_panel
	panel.choose_section(INVALID)
	await _frames(1)
	assert_true(panel._buttons[A.IGNITE_TRAP].disabled)
	assert_false(sim.world.siege.traps.has(INVALID))
	if native:
		var before := sim.live.owner.snapshot()
		var invalid := SiegeCommand.create(
			sim.world.tick + 1, A.IGNITE_TRAP, INVALID, PackedInt32Array([SQUAD])
		)
		assert_false(scene._submit_order(invalid))
		assert_true(sim.live.owner.snapshot() == before)


func _approach_tar(native: bool, oracle: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _prepared(native, false, SQUAD)
	var w := scene.world
	var sim := scene.runner
	if native and sim.live == null:
		fail("Raven did not start in C++")
		scene.queue_free()
		return []
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var squad := w.get_squad(SQUAD)
	var wall := w.siege.fortress
	var gate := wall.segment(16)
	var tar: SiegeTrap = w.siege.traps.get(TARGET)
	assert_true(tar != null and tar.profile.mode == &"tar")
	var panel := scene._hud.siege_panel
	panel.choose_gate(gate.index)
	await _frames(1)
	var door := panel._buttons[A.OPEN_GATE]
	assert_false(door.disabled)
	door.pressed.emit()
	await _frames(1)
	assert_eq(scene.replay.commands.size(), 1)
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	var restored: SimRunner
	var outside_start := squad.anchor
	var n := 1
	for t in range(1, END + 1):
		if t == 2:
			scene.selection.select_ids(PackedInt32Array([SQUAD]))
			var point := Vector2(wall.x + 249.25, gate.center())
			_mouse_at(BattleSpace.project(point))
			n += 1
		if t == 110:
			outside_start = squad.anchor
			assert_true(outside_start.x > wall.x + 240 and squad.wall_section < 0)
			assert_false(SiegeOrders.in_reach(w, squad, tar.position, 195))
			assert_true(outside_start.distance_to(tar.position) > 220)
		if t == 112:
			await _reject_wrong_target(sim, native)
		if t in [110, 113, 126]:
			await _light(TARGET)
			n += 1
			if scene.replay.commands.size() == n:
				var command := scene.replay.commands[n - 1] as SiegeCommand
				assert_true(command != null and command.operation == A.IGNITE_TRAP)
				assert_eq(command.target, TARGET)
				assert_eq(command.queued_order, n - 1)
		if scene.replay.commands.size() != n:
			fail("real contract refused t%d: %d/%d orders" % [t, scene.replay.commands.size(), n])
			break
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		if t >= 110 and t < IGNITED:
			assert_true(
				squad.anchor.distance_to(tar.position) < outside_start.distance_to(tar.position)
			)
			assert_eq(tar.heat_until, 0)
			assert_eq(squad.members[0].z, 0.0)
		if t in [IGNITED, 126, END]:
			assert_eq(tar.heat_until, 319)
			assert_eq(_notices(w), 1)
		if t == 120:
			assert_eq(tar.hp, 45)
		if t == END:
			assert_eq(tar.hp, 25)
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			assert_eq(sim.live.owner.frame().commands, n)
			if row != oracle[t - 1]:
				_report_tar_diff(t, oracle[t - 1], row)
				break
		rows.append(row)
		if restored != null:
			restored.start(1)
			restored.collect()
			restored.live.take_display(restored.world)
			assert_true(restored.live.owner.snapshot() == sim.live.owner.snapshot())
			if t == IGNITED:
				assert_eq(_notices(restored.world), 1, "only the future ignition is delivered")
				restored = null
		if native and t == 115:
			restored = _restore_remote_tar()
	print(
		"REMOTE TAR ",
		native,
		" ticks=",
		rows.size(),
		" origin=",
		outside_start,
		" end=",
		squad.anchor,
		" heat=",
		tar.heat_until,
		" hp=",
		tar.hp
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _notices(w: SimWorld) -> int:
	var count := 0
	for notice: Array in w.siege.notices:
		if notice[0] == "Tar burning at section %d" and notice[1] == [TARGET + 1]:
			count += 1
	return count


func _restore_remote_tar() -> SimRunner:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var sealed := FileAccess.get_file_as_bytes(path)
	var save := BattleSave.read(path)
	if save == null:
		fail("signed save on the approach lost")
		return null
	assert_eq(save.tick, 115)
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var w := BattleSetup.from_replay(scene.db, save.replay)
	var sim := SimRunner.new(w, false)
	var live := scene.runner.live
	if not sim.begin_defense(scene._campaign.state, live.owner._generation):
		fail("tar approach Replay not admitted")
		return null
	if not sim.live.restore(w, save.tick, BattleWitness.taken_orders(save.replay), save.checksum):
		fail("tar approach Replay checksum mismatch")
		return null
	assert_true(sim.live.owner.snapshot() == live.owner.snapshot())
	assert_true(sim.live.enable_display(w))
	assert_true(sim.live.take_display(w).is_empty())
	assert_eq(_notices(w), 0)
	assert_true(FileAccess.get_file_as_bytes(path) == sealed)
	return sim


func _report_tar_diff(t: int, old: PackedInt64Array, next: PackedInt64Array) -> void:
	for i in mini(old.size(), next.size()):
		if old[i] != next[i]:
			fail("remote tar t%d @%d GDS=%d C++=%d" % [t, i, old[i], next[i]])
			return
	fail("remote tar t%d snapshot lengths %d/%d" % [t, old.size(), next.size()])
