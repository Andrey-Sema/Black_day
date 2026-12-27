extends "res://tests/sim/raven_wall_transfer_case.gd"


func _prepare_company(native: bool, occupied: bool) -> void:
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
	var posts := PackedInt32Array([4, 6] if occupied else [2, 7])
	for i in posts.size():
		var w := scene.world
		var wall := w.siege.fortress
		var at := posts[i]
		scene._campaign.post(w, PackedInt32Array([5 + i]), wall.center(wall.segment(at)), at)
		await _frames(3)
	await _advance()


func _run_company(
	native: bool, occupied: bool, oracle: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _prepare_company(native, occupied)
	var w := scene.world
	var sim := scene.runner
	if native and sim.live == null:
		fail("ordinary Raven morning refused native owner")
		scene.queue_free()
		return []
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	var wall := w.siege.fortress
	var taken := PackedInt32Array([4, 6] if occupied else [2, 7])
	var requested := 6 if occupied else 4
	var expected := PackedInt32Array([4, 6])
	var p := [w.get_squad(5), w.get_squad(6)]
	var starts: Dictionary[int, Vector2] = {}
	for i in 2:
		var squad: SimSquad = p[i]
		assert_eq(squad.wall_modules, PackedInt32Array([taken[i], taken[i] + 1]))
		for member: SimUnit in squad.members:
			starts[member.id] = member.pos
	var aim := BattleSpace.project(wall.center(wall.segment(requested)))
	aim.y -= wall.height * BattleSpace.HEIGHT
	scene.call("_center_map", wall.center(wall.segment(requested)))
	await _frames(2)
	var selected := PackedInt32Array([6, 5])
	scene.selection.select_ids(selected)
	_click(aim)
	if scene.replay.commands.size() != 1:
		fail("the real ground pointer did not journal the group wall order")
		scene.queue_free()
		await _frames(1)
		return []
	var order := scene.replay.commands[0] as SiegeCommand
	assert_true(order != null and order.operation == A.MOUNT and order.target == requested)
	if order != null:
		assert_eq(order.squad_ids, selected)
		assert_eq(order.queued_at, 0)
		assert_eq(order.queued_order, 0)
	var last := 30 if occupied else 104
	var arrivals := PackedInt32Array([0, 0])
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	for t in range(1, last + 1):
		sim.start(1)
		sim.collect()
		if native:
			sim.live.take_display(w)
		await _frames(1)
		if t in [1, 24, 48, 96]:
			assert_eq(SiegeAudit.validate(w).size(), 0, "both in-flight corridors must audit")
		for i in 2:
			var squad: SimSquad = p[i]
			for member: SimUnit in squad.members:
				assert_eq(member.z, wall.height)
				if occupied:
					assert_eq(member.pos, starts[member.id])
			if occupied:
				assert_eq(squad.wall_modules, PackedInt32Array([taken[i], taken[i] + 1]))
				assert_true(squad.wall_walk_path.is_empty())
			elif squad.wall_section == expected[i] and arrivals[i] == 0:
				arrivals[i] = t
		if t == 1 and not occupied:
			assert_eq((p[0] as SimSquad).wall_walk_path, PackedInt32Array([2, 3, 4, 5]))
			assert_eq((p[1] as SimSquad).wall_walk_path, PackedInt32Array([6, 7, 8]))
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			assert_eq(sim.live.owner.frame().commands, 1, "one group order in the native journal")
			if row != oracle[t - 1]:
				_report_first(t, oracle[t - 1], row)
				break
		rows.append(row)
		if native and t == 24 and not occupied:
			_restore_company()
	if not occupied and rows.size() == last:
		assert_eq(arrivals, PackedInt32Array([96, 48]))
		for i in 2:
			var squad: SimSquad = p[i]
			assert_eq(squad.wall_modules, PackedInt32Array([expected[i], expected[i] + 1]))
			assert_true(squad.wall_walk_path.is_empty())
			for member: SimUnit in squad.members:
				var dy := 128.0 if i == 0 else -64.0
				assert_eq(member.pos - starts[member.id], Vector2(0, dy))
	print(
		"COMPANY WALL ",
		native,
		" occupied=",
		occupied,
		" ticks=",
		rows.size(),
		" arrivals=",
		arrivals
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _report_first(t: int, old: PackedInt64Array, next: PackedInt64Array) -> void:
	for i in mini(old.size(), next.size()):
		if old[i] != next[i]:
			fail("company wall t%d @%d GDS=%d C++=%d" % [t, i, old[i], next[i]])
			return
	fail("company wall t%d snapshot lengths %d/%d" % [t, old.size(), next.size()])


func _restore_company() -> void:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var sealed := FileAccess.get_file_as_bytes(path)
	var save := BattleSave.read(path)
	if save == null:
		fail("mid-walk signed Replay was not saved")
		return
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	assert_eq(save.tick, 24)
	assert_eq(save.replay.commands.size(), 1)
	var w := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(w, false)
	var live := scene.runner.live
	if not runner.begin_defense(scene._campaign.state, live.owner._generation):
		fail("group wall replay not admitted")
		return
	assert_true(
		runner.live.restore(w, save.tick, BattleWitness.taken_orders(save.replay), save.checksum)
	)
	assert_true(runner.live.owner.snapshot() == live.owner.snapshot())
	for id: int in [5, 6]:
		var actual := w.get_squad(id)
		var original := scene.world.get_squad(id)
		assert_eq(actual.wall_walk_path, original.wall_walk_path)
		assert_eq(actual.wall_walk_target, original.wall_walk_target)
		assert_eq(actual.wall_walk_end, original.wall_walk_end)
		assert_eq(actual.anchor, original.anchor)
	assert_true(runner.live.enable_display(w))
	assert_true(runner.live.take_display(w).is_empty())
	assert_true(FileAccess.get_file_as_bytes(path) == sealed)
