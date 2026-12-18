extends "res://tests/sim/raven_works_case.gd"
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _turns(native: bool, oracle: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _prepared(native)
	scene.ticker.paused = true
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	else:
		assert_true(sim.live != null)
		if sim.live == null:
			print("FORT admission ", w.cpp_failed)
			return []
	var tower: SiegeTower
	for candidate: SiegeTower in w.siege.towers.values():
		if candidate.section == 3 and candidate.profile.id == &"catapult":
			tower = candidate
	assert_true(tower != null, "buy the sector tower through the morning's real treasury")
	if tower == null:
		return []
	scene.call("_center_map", tower.point(w.siege.fortress))
	await _frames(1)
	var point := MarchFortress.tower_foot(w.siege, tower.site)
	assert_eq((scene.get("_battle_input") as Object).call("_open_tower", point), true)
	var popup := scene._hud.tower_popup
	assert_eq(popup.selected_tower(w.siege), tower)
	var right: Button = popup.get("_aim_right")
	var left: Button = popup.get("_aim_left")
	var shape: Array[int] = [15, 30, 45, 60, 60, 45]
	var held: Array[int] = [31, 32, 33, 34, 34, 36]
	var count := scene.replay.commands.size()
	var rows: Array[PackedInt64Array] = []
	var recorder := Recorder.new()
	for t in range(1, 61):
		if t <= shape.size():
			var button := left if t == 6 else right
			assert_true(button.visible and not button.disabled)
			button.pressed.emit()
			await _frames(2)
			assert_eq(scene.replay.commands.size(), count + t)
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		if t <= shape.size():
			assert_eq(tower.aim, shape[t - 1])
			assert_eq(tower.ready_at, held[t - 1])
		var row := sim.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				var old := oracle[t - 1]
				for i in mini(old.size(), row.size()):
					if old[i] != row[i]:
						fail("battle tower frame t%d @%d %d/%d" % [t, i, old[i], row[i]])
						break
				if old.size() != row.size():
					fail("battle tower frame t%d size %d/%d" % [t, old.size(), row.size()])
				break
		rows.append(row)
	if native and rows.size() == 60:
		_reopen_works()
	print(
		"FORT AIM ", native, " matched ", rows.size(), " aim ", tower.aim, " ready ", tower.ready_at
	)
	scene.queue_free()
	await _frames(2)
	return rows


func test_live_catapult_buttons_turn_and_hold() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var oracle := await _turns(false, [])
	assert_eq(oracle.size(), 60)
	if oracle.size() != 60:
		return
	var exact := await _turns(true, oracle)
	assert_eq(exact.size(), 60)
