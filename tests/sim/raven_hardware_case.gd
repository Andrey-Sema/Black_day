extends "res://tests/sim/defense_scene_case.gd"
const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]
const Recorder = preload("res://src/core/siege_checked_state.gd")


func _pick_gate(wall: SiegeFortress, west: bool) -> SiegeSegment:
	if not west:
		return wall.segment(9)
	var best: SiegeSegment
	var dist := INF
	for s: SiegeSegment in wall.ring.pieces:
		if not s.gate or not wall.west_section(s.index):
			continue
		var gap := absf(s.center() - 1187.0)
		if gap < dist:
			dist = gap
			best = s
	return best


func _prepared(native: bool, west: bool, sid: int) -> void:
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
	var gate := _pick_gate(wall, west)
	assert_true(gate != null)
	var line := wall.ring.line_of(gate) if west else wall.x
	scene._campaign.post(
		w, PackedInt32Array([sid]), Vector2(line + (104.0 if west else -104.0), gate.center())
	)
	await _frames(3)
	await _advance()


func _mouse_at(projected: Vector2) -> void:
	var pixel := scene.get_global_transform_with_canvas() * projected
	for pressed: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = pixel
		mouse.pressed = pressed
		var input := BattleSandboxInput.BattleInput.new(mouse)
		(scene.get("_battle_input") as Object).call("_handle_pointer", &"order", input)


func _machine(w: SimWorld, artillery: bool) -> SiegeMachine:
	for m in w.siege.machines:
		if (
			m.active()
			and m.profile.mode == (&"lob" if artillery else &"ram")
			and w.siege.fortress.west_section(m.target_section) == artillery
		):
			return m
	return null


func _hardware(
	native: bool, artillery: bool, oracle: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	const SID := 5
	await _prepared(native, artillery, SID)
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
	var wall := w.siege.fortress
	var gate := _pick_gate(wall, artillery)
	var line := wall.ring.line_of(gate) if artillery else wall.x
	var sign := -1.0 if artillery else 1.0
	var ids := PackedInt32Array([SID])
	var squad := w.get_squad(SID)
	var orders := scene.replay.commands.size()
	var exit := Vector2(line + sign * 117.25, gate.center())
	var click := 135 if artillery else 430
	var aim_tick := 196 if artillery else 519
	var nshots := 0
	var nswings := 0
	var at_click := Vector2.ZERO
	var machine: SiegeMachine
	var live_hp := 0
	var limit := 215 if artillery else 614
	var rows: Array[PackedInt64Array] = []
	var rec := Recorder.new()
	for t in range(1, limit + 1):
		if t == 2:
			scene.call("_submit", SiegeCommand.create(t, A.OPEN_GATE, gate.index))
			orders += 1
		if t == 3:
			scene.selection.select_ids(ids)
			_mouse_at(BattleSpace.project(exit))
			orders += 1
		if t == click:
			assert_true((squad.anchor.x - line) * sign > 70)
			machine = _machine(w, artillery)
			assert_true(machine != null)
			if machine == null:
				break
			assert_eq(machine.id, 8 if artillery else 5)
			assert_eq(machine.bearers, -1, "these engines do not have transport bearers")
			live_hp = machine.hp
			at_click = squad.anchor
			scene.call("_center_map", machine.pos)
			await _frames(1)
			_mouse_at(SiegeView.machine_position(machine))
			orders += 1
			if scene.replay.commands.size() == orders:
				var cmd := scene.replay.commands.back() as SiegeCommand
				assert_true(
					cmd != null and cmd.target == machine.id and cmd.operation == A.ATTACK_ENGINE
				)
		if not artillery and t == 567:
			assert_eq(
				machine.hp, 277, "arrows already damaged the ram before switching to sidearms"
			)
			var planner: BattleOrders = scene.get("_orders")
			scene.call("_submit", planner.action(w, ids, &"fire_hold_fire", false))
			orders += 1
		if scene.replay.commands.size() != orders:
			fail("hardware order refused t%d artillery=%s" % [t, artillery])
			break
		var prev := machine.pos if machine != null else Vector2.ZERO
		var prev_hp := machine.hp if machine != null else 0
		sim.start(1)
		var events := sim.collect()
		if native:
			events.append_array(sim.live.take_display(w))
		await _frames(1)
		if machine != null:
			for e: SimEvent in events:
				var u := w.get_unit(e.source_id)
				if u == null or u.squad_id != SID or e.to != prev:
					continue
				if e.type == SimEvent.Type.FIRE:
					assert_true(artillery or t < 567, "no new shot after Hold fire")
					nshots += 1
					if nshots == 1:
						assert_eq(t, aim_tick)
				elif e.type == SimEvent.Type.SWING:
					nswings += 1
					if nswings == 1:
						assert_eq(t, 614)
						assert_eq(prev_hp - machine.hp, 6, "real short-range hit")
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				var old := oracle[t - 1]
				for i in mini(old.size(), row.size()):
					if old[i] != row[i]:
						fail(
							(
								"chosen engine mismatch artillery %s t%d @%d A %d B %d"
								% [artillery, t, i, old[i], row[i]]
							)
						)
						break
				if old.size() != row.size():
					fail("chosen engine frame size %d/%d" % [old.size(), row.size()])
				break
		rows.append(row)
	if rows.size() == limit:
		assert_true(nshots > 0 and squad.anchor.distance_to(at_click) > 45)
		assert_eq(live_hp, 450 if artillery else 506)
		assert_eq(machine.hp, 416 if artillery else 271)
		assert_true(artillery or nswings > 0)
		if native:
			_restore_exact()
	print(
		"HARDWARE ",
		native,
		" artillery ",
		artillery,
		" compared ",
		rows.size(),
		" attack shots ",
		nshots,
		" swings ",
		nswings,
		" hp ",
		machine.hp if machine != null else -1
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _restore_exact() -> void:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var sealed := FileAccess.get_file_as_bytes(path)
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
	assert_true(runner.live.enable_display(w))
	assert_true(runner.live.take_display(w).is_empty())
	assert_eq(save.replay.commands.size(), scene.replay.commands.size())
	assert_true(FileAccess.get_file_as_bytes(path) == sealed, "opening checkpoint is read-only")
