extends "res://tests/sim/defense_scene_case.gd"

const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const SID := 9
const TARGET := 64
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _prepare_repair(native: bool) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = native
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	LeanEnemy.thin(scene.db)
	await _frames(3)
	var hud := scene._hud
	hud.options.native_battles = false  # The fixture selects the path via launch flags.
	hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	scene._story.dirty = true
	await _frames(2)
	hud.story._select("raven_keep")
	hud.story._deploy.pressed.emit()
	await _frames(3)
	scene.ticker.paused = true
	for key: String in SIX:
		scene._campaign.receive("build", key)
		await _frames(2)
	for i in 2:
		scene._campaign.receive("smithy_crew", "1")
		await _frames(2)
	var w := scene.world
	var wall := w.siege.fortress
	scene._campaign.post(w, PackedInt32Array([SID]), _post(wall))
	await _frames(3)
	await _advance()


## The sappers stand in the yard behind the western wall's piece.
func _post(wall: SiegeFortress) -> Vector2:
	return Vector2(wall.ring.rear_x + 61.0, wall.segment(TARGET).center())


func _open_repair_popup() -> void:
	var w := scene.world
	var wall := w.siege.fortress
	var point := wall.center(wall.segment(TARGET))
	scene.call("_center_map", point)
	await _frames(1)
	var roof := BattleSpace.project(point) - Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	var pixel := scene.get_global_transform_with_canvas() * roof
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = pixel
		mouse.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(mouse)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"select", input)
	await _frames(2)


func _repair_attempt(sim: SimRunner, native: bool) -> void:
	var popup := scene._hud.wall_popup
	scene.selection.select_ids(PackedInt32Array([5]))
	await _open_repair_popup()
	assert_true(popup.visible)
	assert_eq(popup._ring_section, TARGET)
	var button := popup._buttons[A.REPAIR]
	assert_true(button.is_visible_in_tree())
	assert_true(button.disabled, "a soldier without the sapper role cannot repair")
	assert_eq(popup.siege_panel.reason_for(A.REPAIR), UiHints.NEEDS_SAPPERS)
	if native:
		var before := sim.live.owner.snapshot()
		assert_false(
			scene._submit_order(
				SiegeCommand.create(scene.world.tick + 1, A.REPAIR, TARGET, PackedInt32Array([5]))
			)
		)
		assert_true(sim.live.owner.snapshot() == before)
	scene.selection.select_ids(PackedInt32Array([SID]))
	await _frames(2)
	assert_false(button.disabled)
	if not button.disabled:
		button.pressed.emit()
	await _frames(2)
	if scene.replay.commands.size() == 1:
		var order := scene.replay.commands[0] as SiegeCommand
		assert_true(order != null and order.operation == A.REPAIR and order.target == TARGET)
		assert_eq(order.squad_ids, PackedInt32Array([SID]))
		assert_eq(order.queued_at, scene.world.tick)
		assert_eq(order.queued_order, 0)


func _restore_repair() -> SimRunner:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var sealed := FileAccess.get_file_as_bytes(path)
	var save := BattleSave.read(path)
	if save == null:
		fail("signed sapper approach checkpoint missing")
		return null
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	assert_eq(save.tick, scene.world.tick)
	var w := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(w, false)
	var live := scene.runner.live
	if not runner.begin_defense(scene._campaign.state, live.owner._generation):
		fail("sapper repair Replay not admitted")
		return null
	if not runner.live.restore(
		w, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
	):
		fail("replayed sapper approach did not match the signed state")
		return null
	assert_true(runner.live.owner.snapshot() == live.owner.snapshot())
	assert_true(runner.live.enable_display(w))
	assert_true(runner.live.take_display(w).is_empty())
	assert_true(FileAccess.get_file_as_bytes(path) == sealed)
	return runner


func _run_repair(native: bool, oracle: Array[PackedInt64Array]) -> Array[PackedInt64Array]:
	await _prepare_repair(native)
	var w := scene.world
	var sim := scene.runner
	if native and sim.live == null:
		fail("normal Raven with original sapper was refused")
		scene.queue_free()
		return []
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var squad := w.get_squad(SID)
	assert_eq(squad.def.id, &"sapper")
	var post := squad.anchor
	assert_true(post.distance_to(_post(w.siege.fortress)) < 80.0)
	var section := w.siege.fortress.segment(TARGET)
	assert_false(section.gate)
	assert_eq(section.hp, 850)
	assert_true(w.siege.towers_on(TARGET).is_empty())
	var gold := scene._campaign.state.gold
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	var restored: SimRunner
	while w.tick < 2400 and section.hp == section.max_hp:
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
	var base := w.tick - 320
	var hurt := section.hp
	var mended := false
	for t in range(321, 351):
		if t == 325:
			assert_true(section.hp < 850, "real combat damage, not a fixture HP edit")
			hurt = section.hp
			await _repair_attempt(sim, native)
			if scene.replay.commands.size() != 1:
				fail("Repair remained unavailable in the battle")
				break
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		if t in [325, 333]:
			assert_true(squad.anchor.x <= post.x and squad.anchor.x > post.x - 21.0)
		if section.hp > hurt:
			mended = true
			assert_eq(scene._campaign.state.gold, gold)
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t + base)
			assert_false(w.cpp_failed)
			assert_eq(sim.live.owner.frame().commands, 0 if t < 325 else 1)
			if row != oracle[t - 321]:
				_report_repair_diff(t, oracle[t - 321], row)
				break
		rows.append(row)
		if restored != null:
			restored.start(1)
			restored.collect()
			restored.live.take_display(restored.world)
			assert_true(restored.live.owner.snapshot() == sim.live.owner.snapshot())
			if t == 343:
				restored = null
		if native and t == 333:
			restored = _restore_repair()
	assert_true(mended, "the wall is mended")
	print(
		"SAPPER REPAIR ",
		native,
		" checked ",
		rows.size(),
		" anchor ",
		squad.anchor,
		" end HP ",
		section.hp,
		" gold ",
		scene._campaign.state.gold
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _report_repair_diff(t: int, old: PackedInt64Array, next: PackedInt64Array) -> void:
	for i in mini(old.size(), next.size()):
		if old[i] != next[i]:
			fail("sapper repair t%d @%d GDS=%d C++=%d" % [t, i, old[i], next[i]])
			return
	fail("sapper repair t%d snapshot lengths %d/%d" % [t, old.size(), next.size()])
