extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _prepared(native: bool, blocked: bool) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = native
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	LeanEnemy.old_numbers(scene.db)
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
	scene._campaign.post(w, PackedInt32Array([5]), wall.center(wall.segment(4)), 4)
	await _frames(3)
	if blocked:
		w = scene.world
		wall = w.siege.fortress
		scene._campaign.post(w, PackedInt32Array([6]), wall.center(wall.segment(6)), 6)
		await _frames(3)
	await _advance()


func _click(projected: Vector2) -> void:
	var px := scene.get_global_transform_with_canvas() * projected
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.position = px
		e.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(e)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _wall_case(
	native: bool, blocked: bool, oracle: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _prepared(native, blocked)
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	else:
		assert_true(sim.live != null)
		if sim.live == null:
			return []
	var p := w.get_squad(5)
	var rear := w.get_squad(6)
	var starting := p.anchor
	var original := p.wall_modules.duplicate()
	var start_bodies: Dictionary[int,Vector2] = {}
	for u: SimUnit in p.members:
		start_bodies[u.id] = u.pos
	var remote_bodies: Dictionary[int,Vector2] = {}
	for u: SimUnit in rear.members:
		remote_bodies[u.id] = u.pos
	var wall := w.siege.fortress
	assert_eq(p.wall_section, 4)
	assert_eq(original, PackedInt32Array([4, 5]))
	if blocked:
		assert_eq(rear.wall_section, 6)
		assert_eq(rear.wall_modules, PackedInt32Array([6, 7]))
	var aim := (
		BattleSpace.project(wall.center(wall.segment(6)))
		- Vector2(0.0, wall.height * BattleSpace.HEIGHT)
	)
	scene.call("_center_map", wall.center(wall.segment(6)))
	await _frames(2)
	scene.selection.select_ids(PackedInt32Array([5]))
	_click(aim)
	assert_eq(scene.replay.commands.size(), 1)
	if scene.replay.commands.size() != 1:
		fail("actual rampart order was refused by the scene")
		scene.queue_free()
		await _frames(2)
		return []
	var command := scene.replay.commands.back() as SiegeCommand
	assert_true(command != null and command.operation == A.MOUNT and command.target == 6)
	var arrived := 0
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	var last := 30 if blocked else 108
	for t in range(1, last + 1):
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		for u: SimUnit in p.members:
			assert_eq(u.z, wall.height)
		if blocked:
			assert_eq(p.wall_section, 4)
			assert_eq(p.anchor, starting)
			assert_eq(p.wall_modules, original)
			assert_true(p.wall_walk_path.is_empty())
			assert_eq(rear.wall_modules, PackedInt32Array([6, 7]))
			for u: SimUnit in rear.members:
				assert_eq(u.pos, remote_bodies[u.id])
		elif p.wall_section == 6 and arrived == 0:
			arrived = t
		if not blocked and t < 96:
			assert_eq(p.wall_walk_path, PackedInt32Array([4, 5, 6, 7]))
			assert_eq(p.wall_walk_target, 6)
			assert_eq(p.wall_walk_end, starting + Vector2(0, 128))
		if t == 20:
			assert_eq(SiegeAudit.validate(w).size(), 0, "normal scene validation remains green")
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				var expected := oracle[t - 1]
				for i in mini(expected.size(), row.size()):
					if expected[i] != row[i]:
						fail(
							(
								"rampart t%d blocked %s @%d A %d B %d"
								% [t, blocked, i, expected[i], row[i]]
							)
						)
						break
				if expected.size() != row.size():
					fail("rampart t%d row length %d/%d" % [t, expected.size(), row.size()])
				break
		rows.append(row)
		if native and not blocked and t == 37:
			_restore_exact()
	if not blocked and rows.size() == last:
		assert_eq(arrived, 96)
		assert_eq(p.wall_modules, PackedInt32Array([6, 7]))
		assert_eq(p.anchor - starting, Vector2(0, 128))
		for u: SimUnit in p.members:
			assert_eq(u.pos - start_bodies[u.id], Vector2(0, 128))
		assert_true(p.wall_walk_path.is_empty())
	print(
		"RAMPART ",
		native,
		" occupied ",
		blocked,
		" checked ",
		rows.size(),
		" arrival ",
		arrived,
		" anchor ",
		p.anchor,
		" modules ",
		p.wall_modules
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _restore_exact() -> void:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var original := FileAccess.get_file_as_bytes(path)
	var save := BattleSave.read(path)
	assert_true(save != null)
	if save == null:
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var w := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(w, false)
	assert_true(runner.begin_defense(scene._campaign.state, scene.runner.live.owner._generation))
	assert_true(
		runner.live.restore(w, save.tick, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_true(runner.live.owner.snapshot() == scene.runner.live.owner.snapshot())
	assert_eq(w.get_squad(5).wall_section, 4)
	assert_eq(w.get_squad(5).wall_walk_path, PackedInt32Array([4, 5, 6, 7]))
	assert_eq(w.get_squad(5).wall_walk_target, 6)
	assert_eq(w.get_squad(5).wall_walk_end, scene.world.get_squad(5).wall_walk_end)
	assert_true(runner.live.enable_display(w))
	assert_true(runner.live.take_display(w).is_empty())
	assert_true(FileAccess.get_file_as_bytes(path) == original)
