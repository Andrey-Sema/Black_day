extends TestCase
## Short end-to-end checks for applied commands on the C++ assault owner.

const GEN := 7311
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const Checked = preload("res://src/core/siege_checked_state.gd")
var runner: SimRunner
var reference: SimWorld


func _setup() -> bool:
	var db := GameDB.load_default(20)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	reference = BattleSetup.from_replay(db, replay)
	reference.native = null
	reference.soldier_batch = null
	reference.grid.target_mirror = null
	runner = SimRunner.new(BattleSetup.from_replay(db, replay), false)
	if not _native_available():
		return false
	var admitted := runner.begin_assault(state, GEN)
	assert_true(admitted, "C++ assault owner did not admit Ridge Pass")
	if admitted:
		print("native orders: admitted C++ owner generation %d" % GEN)
	return admitted


func _submit(cmd: SimCommand) -> bool:
	if not runner.queue_command(cmd) or not reference.queue_command(cmd):
		fail("rejected %s at tick %d" % [cmd.get_kind(), runner.world.tick])
		return false
	return true


func _step() -> bool:
	reference.step()
	runner.start(1)
	runner.collect()
	if runner.world.cpp_ticks != reference.tick or runner.world.cpp_failed:
		fail("native tick stopped: %s" % runner.live.stopped)
		return false
	var actual := runner.live.owner.snapshot()
	var expected := Checked.new().capture(reference, GEN)
	if actual != expected:
		for i in mini(actual.size(), expected.size()):
			if actual[i] != expected[i]:
				fail(
					(
						"native tick %d field %d: %d != %d"
						% [reference.tick, i, actual[i], expected[i]]
					)
				)
				return false
		fail("native snapshot length differs at tick %d" % reference.tick)
		return false
	print("native orders: applied C++ tick %d" % runner.world.cpp_ticks)
	return true


func test_group_move_queue_and_cancel() -> void:
	if not _setup():
		return
	var army := reference.allied_squads(1)
	var ids := PackedInt32Array([army[0].id, army[2].id])
	var point := army[0].anchor + Vector2(-147.25, 67.5)
	if not _submit(MoveCommand.create(1, ids, point)):
		return
	if not _submit(
		RetreatCommand.create(1, ids, point + Vector2(95, 20), FormationPlan.Arrangement.LINE, true)
	):
		return
	if not _step():
		return
	for id in ids:
		var squad := runner.world.get_squad(id)
		assert_eq(squad.order, SimSquad.Order.MOVE)
		assert_eq(squad.order_queue.size(), 1)
		if not squad.order_queue.is_empty():
			assert_eq(squad.order_queue[0].kind, SimSquad.Order.RETREAT)
	if not _submit(MoveCommand.create(2, ids, point + Vector2(-40, 50))):
		return
	if not _step():
		return
	for id in ids:
		assert_eq(runner.world.get_squad(id).order, SimSquad.Order.MOVE)
		assert_true(runner.world.get_squad(id).order_queue.is_empty())


func test_attack_and_queued_attack_move() -> void:
	if not _setup():
		return
	var squad := reference.allied_squads(1)[0]
	var target := reference.allied_squads(0)[0]
	var ids := PackedInt32Array([squad.id])
	if not _submit(AttackCommand.create(1, ids, target.id)):
		return
	if not _submit(
		AttackMoveCommand.create(
			1, ids, squad.anchor + Vector2(-160, 30), FormationPlan.Arrangement.LINE, true
		)
	):
		return
	if not _step():
		return
	var actual := runner.world.get_squad(squad.id)
	assert_eq(actual.order, SimSquad.Order.ATTACK)
	assert_eq(actual.order_target_id, target.id)
	assert_eq(actual.order_queue.size(), 1)
	if not actual.order_queue.is_empty():
		assert_eq(actual.order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)


func test_formation_and_stance() -> void:
	if not _setup():
		return
	var squad := reference.allied_squads(1)[0]
	var ids := PackedInt32Array([squad.id])
	if not _submit(SetFormationCommand.create(1, ids, FormationDef.Kind.LOOSE)):
		return
	if not _submit(SetStanceCommand.create(1, ids, SimSquad.Stance.DEFENSIVE)):
		return
	if not _step():
		return
	var actual := runner.world.get_squad(squad.id)
	assert_eq(actual.formation, FormationDef.Kind.LOOSE)
	assert_eq(actual.stance, SimSquad.Stance.DEFENSIVE)


func test_owner_rejects_when_native_disabled() -> void:
	var db := GameDB.load_default(20)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	var world := BattleSetup.from_replay(db, replay)
	var trial := SimRunner.new(world, false)
	var admitted := trial.begin_assault(state, GEN)
	NativeBridge.enabled = enabled
	assert_false(admitted, "disabled native owner must not be admitted")
	assert_true(trial.live == null, "disabled native owner must not be attached")
	assert_eq(world.cpp_ticks, 0)
	print("native orders: disabled owner correctly refused")


func _native_available() -> bool:
	if NativeBridge.enabled and NativeBridge.available():
		return true
	if OS.get_cmdline_user_args().has("--require-native"):
		fail("--require-native: C++ extension unavailable or disabled")
	else:
		print("native orders skipped: C++ extension unavailable or disabled")
	return false


func _scene_frames(scene: BattleSession, count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")


func _ridge_scene() -> BattleSession:
	var scene := (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = true
	var hud := scene._hud
	hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _scene_frames(scene, 3)
	hud.menu.hide()
	var story := scene._story
	story.open = true
	story.profile = StoryProfile.new()
	story.profile.name = "native_orders_dispatch_test"
	story.profile.completed = PackedStringArray([scene.db.story.start])
	story.dirty = true
	await _scene_frames(scene, 2)
	hud.story._select("ridge_pass")
	hud.story._deploy.pressed.emit()
	await _scene_frames(scene, 3)
	scene.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _scene_frames(scene, 3)
	return scene


func test_right_click_dispatches_native_move_and_records_replay() -> void:
	if not _native_available():
		return
	var scene := await _ridge_scene()
	await _verify_dispatch(scene)
	scene.queue_free()
	await frames(3)


func _verify_dispatch(scene: BattleSession) -> void:
	if scene.runner == null or scene.runner.live == null or not scene._battle_active():
		fail("the Ridge Pass battle did not start with a C++ owner")
		return
	var owner := scene.runner.live.owner
	var w := scene.world
	var start_tick := w.tick
	assert_eq(w.cpp_ticks, start_tick)
	assert_true(scene.replay.commands.is_empty())
	var squad := w.allied_squads(1)[0]
	var start := squad.anchor
	var target := start + Vector2(-183.375, 63.125)
	var screen := scene.get_global_transform_with_canvas() * BattleSpace.project(target)
	scene.selection.select_ids(PackedInt32Array([squad.id]))
	var before := owner.snapshot()
	_click_order(scene, screen)
	await _scene_frames(scene, 2)
	assert_eq(scene.replay.commands.size(), 1, "dispatcher records one accepted command")
	if scene.replay.commands.size() != 1:
		return
	var cmd := scene.replay.commands[0] as MoveCommand
	assert_true(cmd != null and cmd.get_kind() == "move", "recorded command is ordinary MOVE")
	if cmd == null:
		return
	assert_eq(cmd.squad_ids, PackedInt32Array([squad.id]))
	assert_eq(cmd.tick, start_tick + 1)
	assert_true(cmd.point.is_equal_approx(target))
	assert_eq(w.tick, start_tick)
	assert_eq(owner.snapshot(), before, "paused dispatch must not step the owner")
	scene.runner.start(4)
	scene.runner.collect()
	assert_true(scene.runner.live.owner == owner)
	assert_eq(w.cpp_ticks, start_tick + 4)
	assert_false(w.cpp_failed)
	assert_eq(squad.order, SimSquad.Order.MOVE)
	assert_true(squad.order_point.is_equal_approx(target))
	assert_true(squad.anchor != start, "native presentation moves the selected squad")
	assert_true(owner.snapshot() != before)
	print("native orders: recorded user MOVE, then owner advanced to tick %d" % w.cpp_ticks)


func test_unavailable_orders_do_not_displace_an_accepted_native_order() -> void:
	if not _native_available():
		return
	var scene := await _ridge_scene()
	_verify_refused_orders(scene)
	scene.queue_free()
	await frames(3)


func _verify_refused_orders(scene: BattleSession) -> void:
	if scene.runner == null or scene.runner.live == null or not scene._battle_active():
		fail("the Ridge Pass battle did not start with a C++ owner")
		return
	var live := scene.runner.live
	var owner := live.owner
	var w := scene.world
	var start_tick := w.tick
	var next_tick := start_tick + 1
	var squad := w.allied_squads(1)[0]
	var ids := PackedInt32Array([squad.id])
	var target := squad.anchor + Vector2(-183.375, 63.125)
	var move := MoveCommand.create(next_tick, ids, target)
	scene.call("_submit", move)
	assert_eq(scene.replay.commands, [move], "accepted control order is the only replay entry")
	assert_eq(w._pending, [move])
	assert_false(live._packet.is_empty(), "accepted control order reached the C++ owner queue")
	var packet := live._packet.duplicate()
	var replay := scene.replay.to_json()
	var before := owner.snapshot()
	var line_end := target + Vector2(15.0, 160.0)
	var line := FormLineCommand.create(next_tick, ids, target, line_end, false, true)
	assert_false(FormationPlan.drawn_line(w, ids, target, line_end, false, true).is_empty())
	var sortie := SortieCommand.from_rally(
		next_tick, ids, target, target + Vector2(-90.0, 10.0), FormationPlan.Arrangement.LINE, false
	)
	for cmd: SimCommand in [line, sortie]:
		assert_eq(cmd.validate(w), "", "command must be valid before reaching the native ABI")
		scene._campaign.notice = ""
		scene.call("_submit", cmd)
		assert_false(scene._campaign.notice.is_empty(), "refusal must reach the battle UI")
		assert_eq(cmd.queued_at, -1, "refused command must not be taken")
		assert_eq(scene.replay.to_json(), replay, "refused command must not enter the replay")
		assert_eq(w._pending, [move], "refused command must not displace the accepted order")
		assert_eq(live._packet, packet, "refused command must not mutate the native packet")
		assert_eq(owner.snapshot(), before, "refusal must not mutate the owner state")
		assert_eq(w.tick, start_tick)
		assert_true(scene.runner.live == live and w.cpp_owner == owner)
		print("native orders: %s refused atomically before tick %d" % [cmd.get_kind(), next_tick])
	scene.runner.start(1)
	scene.runner.collect()
	assert_true(scene.runner.live == live and w.cpp_owner == owner)
	assert_eq(w.cpp_ticks, next_tick)
	assert_false(w.cpp_failed)
	assert_eq(owner.frame().commands, 1)
	assert_eq(squad.order, SimSquad.Order.MOVE)
	assert_true(squad.order_point.is_equal_approx(target))
	assert_true(squad.order_queue.is_empty())
	assert_eq(scene.replay.to_json(), replay)
	print("native orders: only the accepted order was applied on C++ tick %d" % next_tick)


func _click_order(scene: BattleSession, screen: Vector2, shifted := false) -> void:
	if shifted:
		Input.action_press(&"add_to_selection")
	for down: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_RIGHT
		click.position = screen
		click.pressed = down
		click.shift_pressed = shifted
		scene.call("_unhandled_input", click)
	if shifted:
		Input.action_release(&"add_to_selection")


func test_right_click_enemy_dispatches_native_attack() -> void:
	if not _native_available():
		return
	var scene := await _ridge_scene()
	await _verify_attack_click(scene)
	scene.queue_free()
	await frames(3)


func _verify_attack_click(scene: BattleSession) -> void:
	if scene.runner == null or scene.runner.live == null or not scene._battle_active():
		fail("the Ridge Pass battle did not start with a C++ owner")
		return
	var w := scene.world
	var owner := scene.runner.live.owner
	var start_tick := w.tick
	var selected := w.allied_squads(1)[0]
	var enemy := w.allied_squads(0)[0]
	var ids := PackedInt32Array([selected.id])
	scene.selection.select_ids(ids)
	await _scene_frames(scene, 2)
	var before := owner.snapshot()
	_click_order(scene, _body_screen(scene, enemy.members[0]))
	await _scene_frames(scene, 2)
	assert_eq(scene.replay.commands.size(), 1, "one accepted enemy click must enter the replay")
	if scene.replay.commands.size() != 1:
		return
	var order := scene.replay.commands[0] as AttackCommand
	assert_true(order != null, "right-clicking the enemy body must dispatch ATTACK, not MOVE")
	if order == null:
		return
	assert_eq(order.squad_ids, ids)
	assert_eq(order.target_id, enemy.id)
	assert_eq(order.tick, start_tick + 1)
	assert_false(order.queued)
	assert_eq(owner.snapshot(), before)
	scene.runner.start(1)
	scene.runner.collect()
	assert_true(scene.runner.live.owner == owner and w.cpp_owner == owner)
	assert_eq(w.cpp_ticks, start_tick + 1)
	assert_false(w.cpp_failed)
	assert_eq(owner.frame().commands, 1)
	assert_eq(selected.order, SimSquad.Order.ATTACK)
	assert_eq(selected.order_target_id, enemy.id)
	print(
		(
			"native orders: enemy click recorded ATTACK on squad %d and applied on C++ tick %d"
			% [enemy.id, w.cpp_ticks]
		)
	)


func _body_screen(scene: BattleSession, member: SimUnit) -> Vector2:
	var foot := BattleSpace.project(member.pos, member.z)
	var hit := BattleSpace.body_rect(member, foot).get_center()
	return scene.get_global_transform_with_canvas() * hit


func test_shift_click_queues_native_attack_and_plain_click_replaces_it() -> void:
	if not _native_available():
		return
	var scene := await _ridge_scene()
	await _verify_shift_queue(scene)
	scene.queue_free()
	await frames(3)


func _verify_shift_queue(scene: BattleSession) -> void:
	if scene.runner == null or scene.runner.live == null or not scene._battle_active():
		fail("the Ridge Pass battle did not start with a C++ owner")
		return
	var w := scene.world
	var owner := scene.runner.live.owner
	var start_tick := w.tick
	var squad := w.allied_squads(1)[0]
	var target := w.allied_squads(0)[0]
	var move_to := squad.anchor + Vector2(-183.375, 63.125)
	scene.selection.select_ids(PackedInt32Array([squad.id]))
	await _scene_frames(scene, 2)
	_click_order(scene, scene.get_global_transform_with_canvas() * BattleSpace.project(move_to))
	_click_order(scene, _body_screen(scene, target.members[0]), true)
	await _scene_frames(scene, 2)
	assert_eq(scene.replay.commands.size(), 2, "MOVE and Shift+ATTACK must both enter the replay")
	if scene.replay.commands.size() != 2:
		return
	var move := scene.replay.commands[0] as MoveCommand
	var attack := scene.replay.commands[1] as AttackCommand
	assert_true(move != null and attack != null, "replay must preserve MOVE then ATTACK")
	if move == null or attack == null:
		return
	assert_eq(move.get_kind(), "move")
	assert_false(move.queued)
	assert_eq(attack.target_id, target.id)
	assert_true(attack.queued)
	assert_eq(move.tick, start_tick + 1)
	assert_eq(attack.tick, move.tick)
	scene.runner.start(1)
	scene.runner.collect()
	assert_true(scene.runner.live.owner == owner and w.cpp_owner == owner)
	assert_eq(w.cpp_ticks, start_tick + 1)
	assert_false(w.cpp_failed)
	assert_eq(owner.frame().commands, 2)
	assert_eq(squad.order, SimSquad.Order.MOVE)
	assert_eq(squad.order_queue.size(), 1)
	if squad.order_queue.size() == 1:
		assert_eq(squad.order_queue[0].kind, SimSquad.Order.ATTACK)
		assert_eq(squad.order_queue[0].target_id, target.id)
	var replace_to := move_to + Vector2(-50.0, 38.0)
	_click_order(scene, scene.get_global_transform_with_canvas() * BattleSpace.project(replace_to))
	await _scene_frames(scene, 2)
	assert_eq(scene.replay.commands.size(), 3, "replacement MOVE must also enter the replay")
	if scene.replay.commands.size() != 3:
		return
	var replace := scene.replay.commands[2] as MoveCommand
	assert_true(replace != null and replace.get_kind() == "move" and not replace.queued)
	if replace == null:
		return
	assert_eq(replace.tick, start_tick + 2)
	scene.runner.start(1)
	scene.runner.collect()
	assert_true(scene.runner.live.owner == owner and w.cpp_owner == owner)
	assert_eq(w.cpp_ticks, start_tick + 2)
	assert_false(w.cpp_failed)
	assert_eq(owner.frame().commands, 3)
	assert_eq(squad.order, SimSquad.Order.MOVE)
	assert_true(squad.order_point.is_equal_approx(replace_to))
	assert_true(squad.order_queue.is_empty())
	print(
		(
			"native orders: Shift+ATTACK was queued at C++ t%d, replaced by MOVE at t%d"
			% [start_tick + 1, start_tick + 2]
		)
	)


func test_engine_panel_dispatches_native_ram_approach_to_gate() -> void:
	if not _native_available():
		return
	var scene := await _ridge_scene()
	await _verify_gate_approach(scene)
	scene.queue_free()
	await frames(3)


func _verify_gate_approach(scene: BattleSession) -> void:
	if scene.runner == null or scene.runner.live == null or not scene._battle_active():
		fail("the Ridge Pass battle did not start with a C++ owner")
		return
	var w := scene.world
	var owner := scene.runner.live.owner
	var start_tick := w.tick
	var ram: SiegeMachine
	for machine in w.siege.machines:
		if machine.profile.id == &"ram" and machine.active():
			ram = machine
			break
	assert_true(ram != null, "the authored assault must have a player ram")
	if ram == null:
		return
	assert_false(ram.player_ordered)
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var gate_center := wall.center(gate)
	var origin := ram.pos
	var before := owner.snapshot()
	var engines := scene._hud.engines
	assert_true(engines.select_engine(ram.id), "the ram appears in the real engine panel")
	engines._aim.pressed.emit()
	assert_true(engines.aiming)
	var screen := (
		scene.get_global_transform_with_canvas() * BattleSpace.project(gate_center, wall.height)
	)
	_click_order(scene, screen)
	await _scene_frames(scene, 3)
	assert_false(engines.aiming)
	assert_eq(scene.replay.commands.size(), 1, "the gate click records one engine command")
	if scene.replay.commands.size() != 1:
		return
	var command := scene.replay.commands[0] as AssaultPlayerCommand
	assert_true(command != null)
	if command == null:
		return
	assert_eq(command.action, AssaultPlayerCommand.Action.ADVANCE)
	assert_eq(command.engine_id, ram.id)
	assert_eq(command.section, gate.index)
	assert_eq(command.tick, start_tick + 1)
	assert_eq(owner.snapshot(), before)
	scene.runner.start(8)
	scene.runner.collect()
	assert_true(scene.runner.live.owner == owner and w.cpp_owner == owner)
	assert_eq(w.cpp_ticks, start_tick + 8)
	assert_false(w.cpp_failed)
	assert_eq(owner.frame().commands, 1)
	assert_true(ram.player_ordered)
	assert_eq(ram.target_section, gate.index)
	assert_true(ram.pos.distance_squared_to(gate_center) < origin.distance_squared_to(gate_center))
	print(
		(
			"native orders: ram %d approached gate %d by C++ t%d (distance %.2f -> %.2f)"
			% [
				ram.id,
				gate.index,
				w.cpp_ticks,
				origin.distance_to(gate_center),
				ram.pos.distance_to(gate_center)
			]
		)
	)
