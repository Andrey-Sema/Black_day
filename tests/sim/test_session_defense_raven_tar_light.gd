extends "res://tests/sim/raven_works_case.gd"
const Recorder = preload("res://src/core/siege_checked_state.gd")
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]


func _ignite(native: bool, oracle: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _open(native, "raven_keep", SIX)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var tar: SiegeTrap = w.siege.traps.get(13)
	assert_true(tar != null and tar.profile.mode == &"tar")
	var rows: Array[PackedInt64Array] = []
	var recorder := Recorder.new()
	scene.call("_submit", SiegeCommand.create(1, A.MOUNT, 14, PackedInt32Array([5])))
	var entries := scene.replay.commands.size()
	for t in range(1, 371):
		if t in [323, 325]:
			var archer := w.get_squad(5)
			assert_eq(archer.wall_section, 14)
			assert_true(SiegeOrders.in_reach(w, archer, tar.position, 195))
			scene.selection.select_ids(PackedInt32Array([5]))
			var panel := scene._hud.siege_panel
			panel.choose_section(13)
			await _frames(2)
			var buttons: Dictionary = panel.get("_buttons")
			var light: Button = buttons.get(A.IGNITE_TRAP)
			assert_true(light != null and not light.disabled)
			light.pressed.emit()
			await _frames(2)
			entries += 1
			assert_eq(scene.replay.commands.size(), entries, "real Light tar action")
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		if t in [323, 325]:
			assert_eq(tar.heat_until, 523)
			var count := 0
			for n: Array in w.siege.notices:
				if n[0] == "Tar burning at section %d" and n[1] == [14]:
					count += 1
			assert_eq(count, 1, "no second tar notice or restarted timer")
		var row := sim.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				var old := oracle[t - 1]
				for i in mini(old.size(), row.size()):
					if old[i] != row[i]:
						fail("tar parity t%d @%d %d/%d" % [t, i, old[i], row[i]])
						break
				if row.size() != old.size():
					fail("tar state t%d size %d/%d" % [t, old.size(), row.size()])
				break
		rows.append(row)
	print("FORT TAR ", native, " matched ", rows.size(), " HP ", tar.hp, " heat ", tar.heat_until)
	if rows.size() == 370:
		assert_true(tar.hp < 65)
		if native:
			_reopen_works()
	scene.queue_free()
	await _frames(2)
	return rows


func test_live_tar_button_and_duplicate_ignition() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var baseline := await _ignite(false, [])
	assert_eq(baseline.size(), 370)
	if baseline.size() != 370:
		return
	var candidate := await _ignite(true, baseline)
	assert_eq(candidate.size(), 370)
