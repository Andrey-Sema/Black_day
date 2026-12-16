extends "res://tests/sim/raven_group_gate_case.gd"


func _door(id: int, closing := false) -> void:
	var panel := scene._hud.siege_panel
	panel.choose_gate(id)
	await _frames(1)
	assert_eq(panel._active_gate, id)
	var button := panel._buttons[A.OPEN_GATE]
	assert_false(button.disabled)
	assert_eq(button.text, "Close gate" if closing else "Open gate")
	button.pressed.emit()
	await _frames(1)


func _fire() -> void:
	await _frames(1)
	var button := scene._hud.panel._buttons[&"fire_hold_fire"]
	assert_false(button.disabled)
	button.pressed.emit()
	await _frames(1)


func _wire(t: int, first: String, second: String, n: int) -> void:
	var journal := scene.replay.commands
	assert_eq(journal.size(), n + 2)
	if journal.size() < n + 2:
		return
	for j in 2:
		var row := journal[n + j]
		assert_eq(row.get_kind(), first if j == 0 else second)
		assert_eq(row.tick, t)
		assert_eq(row.queued_at, t - 1)
		assert_eq(row.queued_order, n + j)


func _restore_pair() -> SimRunner:
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	var saved_bytes := FileAccess.get_file_as_bytes(path)
	var save := BattleSave.read(path)
	if save == null:
		fail("signed order-pair save refused")
		return null
	assert_eq(save.tick, scene.world.tick)
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var w := BattleSetup.from_replay(scene.db, save.replay)
	var sim := SimRunner.new(w, false)
	if not sim.begin_defense(scene._campaign.state, scene.runner.live.owner._generation):
		fail("order-pair replay not admitted")
		return null
	if not sim.live.restore(w, save.tick, BattleWitness.taken_orders(save.replay), save.checksum):
		fail("order-pair replay failed validation")
		return null
	assert_true(sim.live.owner.snapshot() == scene.runner.live.owner.snapshot())
	assert_true(sim.live.enable_display(w))
	assert_true(sim.live.take_display(w).is_empty())
	assert_true(FileAccess.get_file_as_bytes(path) == saved_bytes)
	return sim


func _paired_run(
	native: bool, variant: String, oracle: Array[PackedInt64Array]
) -> Array[PackedInt64Array]:
	var west := variant == "open"
	var id := 5 if variant == "fire" else 10
	var ids := PackedInt32Array([id])
	await _prepared(native, west, ids)
	var w := scene.world
	var sim := scene.runner
	if not native:
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
	elif sim.live == null:
		fail("Raven day one not admitted")
		scene.queue_free()
		return []
	scene.selection.select_ids(ids)
	var squad := w.get_squad(id)
	var anchor := squad.anchor
	var wall := w.siege.fortress
	var gate_id := 52 if west else 9
	var gate := wall.segment(gate_id)
	var line := wall.ring.line_of(gate) if west else wall.x
	var exterior := Vector2(line - 107.25, gate.center())
	var inside := Vector2(anchor.x - 50.25, anchor.y + 1.25)
	var finish := inside + Vector2(-40.5, 0.5)
	var seen := 0
	var rec := Recorder.new()
	var rows: Array[PackedInt64Array] = []
	if variant == "open":
		if native:
			_click(exterior)
			assert_true(scene.replay.commands.is_empty())
		await _door(gate_id)
		if native:
			# One gate order has already been accepted. A move through the
			# adjacent solid module is refused, without opening the live gate,
			# changing its revision or erasing the first command.
			var before := sim.live.owner.snapshot()
			_click(exterior + Vector2(0, 260))
			assert_eq(scene.replay.commands.size(), 1)
			assert_true(sim.live.owner.snapshot() == before)
			assert_false(gate.leaves_open)
		_click(exterior)
		_wire(1, "siege", "move", 0)
	elif variant == "close":
		_click(inside)
		await _door(gate_id)
		_wire(1, "move", "siege", 0)
	else:
		await _fire()
		_click(inside)
		_wire(1, "set_fire_mode", "move", 0)
	if scene.replay.commands.size() != 2:
		fail("actual t0 HUD pair was not admitted")
		scene.queue_free()
		await _frames(1)
		return []
	var restored: SimRunner
	if native:
		restored = _restore_pair()
		if restored == null:
			scene.queue_free()
			await _frames(1)
			return []
	var count := 1 if not west else 120
	if variant == "close":
		count = 70
	elif variant == "fire":
		count = 30
	for t in range(1, count + 1):
		if variant == "close" and t == 2:
			_click(finish, true)
			await _door(gate_id, true)
			_wire(2, "move", "siege", 2)
			assert_true((scene.replay.commands.back() as SiegeCommand).operation == A.CLOSE_GATE)
		if native and variant == "open" and t == 1:
			# A third click is unsupported but cannot cancel the accepted pair.
			assert_false(scene._submit_order(MoveCommand.create(1, ids, exterior + Vector2(-7, 0))))
			assert_eq(scene.replay.commands.size(), 2)
		sim.start(1)
		sim.collect()
		await _frames(1)
		if t == 1:
			if variant == "open" or variant == "close":
				assert_true(gate.leaves_open)
			else:
				assert_eq(squad.fire_mode, SimSquad.FireMode.HOLD_FIRE)
			if native:
				assert_eq(sim.live.owner.frame().commands, 2)
				assert_eq(restored.live.owner.frame().commands, 0)
				var events: Array[SimEvent] = []
				assert_true(restored.live.advance(restored.world))
				assert_true(restored.live.present(restored.world, events, true))
				assert_true(restored.live.owner.snapshot() == sim.live.owner.snapshot())
				assert_eq(restored.live.owner.frame().commands, 2)
				restored = null
		if variant == "close" and t == 2:
			assert_false(gate.leaves_open)
			assert_eq(squad.order_queue.size(), 1)
			var queued := scene.replay.commands[2] as MoveCommand
			assert_true(queued != null and queued.queued)
			if queued != null and not squad.order_queue.is_empty():
				assert_eq(squad.order_queue[0].point, queued.point)
			if native:
				assert_eq(sim.live.owner.frame().commands, 4)
				var after_close := _restore_pair()
				assert_true(after_close != null)
		var row := sim.live.owner.snapshot() if native else rec.capture(w, 1)
		row[1] = 1
		if native:
			if t > oracle.size():
				fail("native pair did not finish with the reference")
				break
			assert_eq(w.cpp_ticks, t)
			assert_false(w.cpp_failed)
			if row != oracle[t - 1]:
				_first_pair_diff(t, variant, row, oracle[t - 1])
				break
		rows.append(row)
		if west and squad.members[0].pos.x <= line - 40.0:
			seen = t
			break
	if west:
		assert_true(seen > 0, "captain must physically cross the west gate")
	elif variant == "close":
		assert_true(squad.order_queue.is_empty())
		assert_true(squad.anchor.x < inside.x - 30)
	else:
		assert_true(squad.anchor.distance_to(inside) < anchor.distance_to(inside) - 10)
	print(
		"ORDER PAIR ",
		variant,
		" native ",
		native,
		" ticks ",
		rows.size(),
		" crossing ",
		seen,
		" ends ",
		squad.anchor,
		" gate open ",
		gate.leaves_open
	)
	scene.queue_free()
	await _frames(2)
	return rows


func _first_pair_diff(t: int, variant: String, a: PackedInt64Array, b: PackedInt64Array) -> void:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			fail("pair %s t%d @%d native %d gds %d" % [variant, t, i, a[i], b[i]])
			return
	fail("pair %s t%d length %d/%d" % [variant, t, a.size(), b.size()])
