extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _prepared(native: bool, west: bool, ids: PackedInt32Array) -> void:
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
	for n in ids.size():
		var w := scene.world
		var gate := w.siege.fortress.segment(60 if west else 9)
		var line := w.siege.fortress.ring.line_of(gate) if west else w.siege.fortress.x
		var x := line + (102.0 + n * 115.0) * (1 if west else -1)
		scene._campaign.post(w, PackedInt32Array([ids[n]]), Vector2(x, gate.center()))
		await _frames(3)
	await _advance()


func _click(point: Vector2, queued := false) -> void:
	var pixel := scene.get_global_transform_with_canvas() * BattleSpace.project(point)
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = pixel
		mouse.pressed = pressed
		mouse.shift_pressed = queued
		if queued:
			Input.action_press(&"add_to_selection")
		var input := BattleSandboxInput.BattleInput.new(mouse)
		if queued:
			Input.action_release(&"add_to_selection")
		assert_eq(input.toggle_selection, queued)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _passage(
	native: bool, west: bool, ids: PackedInt32Array, oracle: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	await _prepared(native, west, ids)
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	else:
		assert_true(sim.live != null, "normal morning posting still admits this Raven")
		if sim.live == null:
			return []
	var wall := w.siege.fortress
	var gate := 60 if west else 9
	var g := wall.segment(gate)
	var line := wall.ring.line_of(g) if west else wall.x
	var sign := -1.0 if west else 1.0
	var exit := Vector2(line + sign * 107.25, g.center())
	var entry := Vector2(line - sign * 102.25, g.center())
	var seen := PackedInt32Array()
	var bodies_left: Dictionary[int,bool] = {}
	var returned := 0
	var rows: Array[PackedInt64Array] = []
	var saved := false
	var recorder := Recorder.new()
	scene.selection.select_ids(ids)
	for id in ids:
		var s := w.get_squad(id)
		print("GTEAM ", native, " ", id, " ", s.def.id, " ", s.anchor, " bodies ", s.members.size())
	var orders := scene.replay.commands.size()
	if native:
		_click(exit)
		assert_eq(scene.replay.commands.size(), orders, "closed gate refuses the outside click")
		scene._campaign.notice = ""
	for t in range(1, 521):
		if t == 1:
			scene.call("_submit", SiegeCommand.create(1, A.OPEN_GATE, gate))
			orders += 1
		if t == 2 and ids.size() > 1:
			var planner: BattleOrders = scene.get("_orders")
			scene.call("_submit", planner.action(w, ids, &"formation_column", false))
			orders += 1
		if t == 3:
			_click(exit)
			_click(entry, true)
			orders += 2
		if scene.replay.commands.size() != orders:
			fail("actual gate-group command refused t%d gate %d" % [t, gate])
			break
		sim.start(1)
		sim.collect()
		await _frames(1)
		if t == 3:
			for id in ids:
				var s := w.get_squad(id)
				assert_eq(s.order_queue.size(), 1)
				if not s.order_queue.is_empty():
					print(
						"GROUTE ",
						id,
						" ",
						line,
						" to ",
						s.order_point,
						" queue ",
						s.order_queue[0].point
					)
		var row := sim.live.owner.snapshot() if native else recorder.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				var old := oracle[t - 1]
				for i in mini(old.size(), row.size()):
					if old[i] != row[i]:
						fail("gate-group parity %d t%d @%d %d/%d" % [gate, t, i, old[i], row[i]])
						break
				if old.size() != row.size():
					fail("gate-group length %d t%d %d/%d" % [gate, t, old.size(), row.size()])
				break
		rows.append(row)
		if t >= 3:
			var whole := true
			for id in ids:
				var s := w.get_squad(id)
				var outside_members := 0
				var any_returned := false
				for u: SimUnit in s.members:
					var side := (u.pos.x - line) * sign
					if side >= 40.0:
						outside_members += 1
						bodies_left[u.id] = true
					elif side <= -30.0 and bodies_left.has(u.id):
						any_returned = true
				if id not in seen and outside_members > 0 and (s.anchor.x - line) * sign >= 55:
					seen.append(id)
					print(
						"GEXIT ", native, " ", id, " t", t, " ", s.anchor, " body ", outside_members
					)
				if id not in seen or not any_returned or (s.anchor.x - line) * sign > -42.0:
					whole = false
			if native and not saved and not seen.is_empty():
				saved = true
				_restore_exact(ids)
			if whole:
				returned = t
				break
	print("GRETURN ", native, " ", west, " ", seen, " t", returned, " checked ", rows.size())
	for id in ids:
		var s := w.get_squad(id)
		print(
			"GEND ", id, " ", s.anchor, " target ", s.order_point, " queue ", s.order_queue.size()
		)
	assert_true(returned > 0, "every selected squad truly returns through the same gate")
	scene.queue_free()
	await _frames(2)
	return rows


func _restore_exact(ids: PackedInt32Array) -> void:
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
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
	for id in ids:
		var before := scene.world.get_squad(id)
		var after := w.get_squad(id)
		assert_eq(after.order_point, before.order_point)
		assert_eq(after.order_queue.size(), before.order_queue.size())
		for i in before.order_queue.size():
			assert_eq(after.order_queue[i].point, before.order_queue[i].point)

	assert_true(runner.live.enable_display(w))
	assert_true(runner.live.take_display(w).is_empty())
