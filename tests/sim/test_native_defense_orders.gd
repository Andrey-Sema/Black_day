extends "res://tests/sim/raven_works_case.gd"
## Exercise the real battle input and HUD handlers against an admitted C++ defense.

const SIX := ["market", "smithy", "house", "tenement", "barracks", "infirmary"]


func _native_ready() -> bool:
	if NativeBridge.enabled and NativeBridge.available():
		return true
	if OS.get_cmdline_user_args().has("--require-native"):
		fail("C++ extension unavailable for defense-order tests")
	return false


func _owner() -> SiegeSession:
	if scene.runner == null or scene.world == null:
		fail("Raven defense scene did not start")
		return null
	if scene.runner.live == null or not scene._battle_active():
		fail("Raven defense not admitted: %s" % SimRoute.refusal(scene.world, true))
		return null
	assert_eq(scene.world.cpp_ticks, scene.world.tick)
	assert_false(scene.world.cpp_failed)
	return scene.runner.live.owner


func _done() -> void:
	scene.queue_free()
	await frames(3)


func _turn(receipt: SiegeSession, count: int, steps: int = 1) -> void:
	var w := scene.world
	var expected := w.tick + steps
	scene.runner.start(steps)
	scene.runner.collect()
	await _frames(1)
	assert_true(scene.runner.live.owner == receipt and w.cpp_owner == receipt)
	assert_eq(w.cpp_ticks, expected)
	assert_eq(w.tick, expected)
	assert_false(w.cpp_failed)
	assert_eq(receipt.frame().commands, count)
	assert_empty(w.validate())


func _click(pixel: Vector2, button: MouseButton, shift: bool = false) -> void:
	if shift:
		Input.action_press(&"add_to_selection")
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = button
		mouse.position = pixel
		mouse.pressed = down
		mouse.shift_pressed = shift
		scene.call("_unhandled_input", mouse)
	if shift:
		Input.action_release(&"add_to_selection")


func _screen(projected: Vector2) -> Vector2:
	return scene.get_global_transform_with_canvas() * projected


func _enemy_screen(enemy: SimSquad) -> Vector2:
	var body := enemy.members[0]
	var foot := BattleSpace.project(body.pos, body.z)
	return _screen(BattleSpace.body_rect(body, foot).get_center())


func test_group_click_shift_attack_replacement_and_direct_attack() -> void:
	if not _native_ready():
		return
	await _open(true, "raven_keep", SIX)
	var owner := _owner()
	if owner != null:
		await _group_orders(owner)
	await _done()


func _group_orders(owner: SiegeSession) -> void:
	# The opponent's first wave is published by the first native tick.
	await _turn(owner, 0)
	var w := scene.world
	var start := w.tick
	var ids := PackedInt32Array([10, 11])
	var target := w.get_squad(13)
	if (
		target == null
		or target.members.is_empty()
		or w.get_squad(10) == null
		or w.get_squad(11) == null
	):
		fail("Raven group fixture is missing squads")
		return
	scene.selection.select_ids(ids)
	await _frames(2)
	var before := owner.snapshot()
	var move_to := Vector2(655.25, 730.5)
	_click(_screen(BattleSpace.project(move_to)), MOUSE_BUTTON_RIGHT)
	_click(_enemy_screen(target), MOUSE_BUTTON_RIGHT, true)
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 2, scene._campaign.notice)
	if scene.replay.commands.size() != 2:
		return
	var move := scene.replay.commands[0] as MoveCommand
	var attack := scene.replay.commands[1] as AttackCommand
	assert_true(move != null and attack != null)
	if move == null or attack == null:
		return
	assert_eq(move.get_kind(), "move")
	assert_eq(move.squad_ids, ids)
	assert_true(move.point.is_equal_approx(move_to))
	assert_false(move.queued)
	assert_eq(attack.squad_ids, ids)
	assert_eq(attack.target_id, target.id)
	assert_true(attack.queued)
	assert_eq(move.tick, start + 1)
	assert_eq(attack.tick, start + 1)
	assert_eq(owner.snapshot(), before, "acceptance is not a committed native tick")
	await _turn(owner, 2)
	for id in ids:
		var squad := w.get_squad(id)
		assert_eq(squad.order, SimSquad.Order.MOVE)
		assert_eq(squad.order_queue.size(), 1)
		if squad.order_queue.size() == 1:
			assert_eq(squad.order_queue[0].kind, SimSquad.Order.ATTACK)
			assert_eq(squad.order_queue[0].target_id, target.id)

	await _replace_group_order(owner, ids)
	_click(_enemy_screen(target), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 4, scene._campaign.notice)
	await _turn(owner, 4)
	for id in ids:
		assert_eq(w.get_squad(id).order, SimSquad.Order.ATTACK)
		assert_eq(w.get_squad(id).order_target_id, target.id)


func _replace_group_order(owner: SiegeSession, ids: PackedInt32Array) -> void:
	var destination := Vector2(574.75, 738.25)
	var w := scene.world
	var placements := FormationPlan.move(w, ids, destination, FormationPlan.Arrangement.LINE, false)
	assert_eq(placements.size(), ids.size())
	_click(_screen(BattleSpace.project(destination)), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 3, scene._campaign.notice)
	await _turn(owner, 3)
	for placement in placements:
		var squad := placement.squad
		assert_eq(squad.order, SimSquad.Order.MOVE)
		assert_true(squad.order_point.is_equal_approx(placement.point))
		assert_true(squad.order_queue.is_empty(), "plain click replaces the Shift queue")


func test_gate_and_catapult_hud_controls_commit_on_cpp() -> void:
	if not _native_ready():
		return
	await _prepared(true)
	var owner := _owner()
	if owner != null:
		await _gate_and_tower(owner)
	await _done()


func _gate_and_tower(owner: SiegeSession) -> void:
	var w := scene.world
	var siege := w.siege
	var gate := siege.fortress.segment(siege.fortress.gate_index)
	var panel := scene._hud.siege_panel
	var gate_button: Button = panel._buttons[A.OPEN_GATE]
	scene._hud.bar.show()
	scene._hud.bar.show_page(&"walls")
	panel.choose_gate(gate.index)
	await _frames(2)
	assert_false(gate.leaves_open)
	assert_true(gate_button.is_visible_in_tree() and not gate_button.disabled)
	assert_eq(gate_button.text, "Open gate")
	gate_button.pressed.emit()
	await _frames(2)
	_check_siege_order(1, A.OPEN_GATE, gate.index)
	await _turn(owner, 1)
	assert_true(gate.leaves_open)
	assert_true(gate_button.is_visible_in_tree() and not gate_button.disabled)
	assert_eq(gate_button.text, "Close gate")
	gate_button.pressed.emit()
	await _frames(2)
	_check_siege_order(2, A.CLOSE_GATE, gate.index)
	await _turn(owner, 2)
	assert_false(gate.leaves_open)

	var tower: SiegeTower
	for found: SiegeTower in siege.towers.values():
		if found.section == 3 and found.profile.id == &"catapult":
			tower = found
	assert_true(tower != null, "no campaign-built catapult")
	if tower == null:
		return
	scene.call("_center_map", tower.point(siege.fortress))
	await _frames(2)
	_click(_screen(MarchFortress.tower_foot(siege, tower.site)), MOUSE_BUTTON_LEFT)
	await _frames(2)
	var popup := scene._hud.tower_popup
	assert_eq(popup.selected_tower(siege), tower)
	if popup.selected_tower(siege) != tower:
		return
	var turn: Button = popup.get("_aim_right")
	assert_true(turn.visible and not turn.disabled)
	var old_aim := tower.aim
	turn.pressed.emit()
	await _frames(2)
	_check_siege_order(3, A.AIM_TOWER, tower.section)
	await _turn(owner, 3)
	assert_eq(tower.aim, old_aim + 15)


func _check_siege_order(total: int, action: SiegeCommand.Action, target: int) -> void:
	assert_eq(scene.replay.commands.size(), total, scene._campaign.notice)
	if scene.replay.commands.size() != total:
		return
	var order := scene.replay.commands[total - 1] as SiegeCommand
	assert_true(order != null)
	if order == null:
		return
	assert_eq(order.operation, action)
	assert_eq(order.target, target)


func test_sortie_toolbar_and_pointer_take_one_native_order_with_two_legs() -> void:
	if not _native_ready():
		return
	await _open(true, "raven_keep", SIX)
	var owner := _owner()
	if owner != null:
		await _sortie_order(owner)
	await _done()


func _sortie_order(owner: SiegeSession) -> void:
	var w := scene.world
	var hero := w.get_squad(10)
	if hero == null:
		fail("Raven sortie fixture is missing its captain")
		return
	var wall := w.siege.fortress
	var rally := (hero.anchor + Vector2(-107.25, 18.25)).round()
	var destination := Vector2(wall.x + 85.25, wall.segment(wall.gate_index).center())
	var initial := hero.anchor
	scene.selection.select_ids(PackedInt32Array([hero.id]))
	scene._hud.bar.show()
	scene._hud.bar.show_page(CommandBar.ORDERS)
	await _frames(2)
	_order_button(&"set_rally_point")
	await _frames(1)
	_click(_screen(BattleSpace.project(rally)), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 0, "placing a rally point is not a battle order")
	_order_button(&"sortie")
	await _frames(1)
	_click(_screen(BattleSpace.project(destination)), MOUSE_BUTTON_RIGHT)
	await _frames(2)
	assert_eq(scene.replay.commands.size(), 1, scene._campaign.notice)
	if scene.replay.commands.size() != 1:
		return
	var order := scene.replay.commands[0] as SortieCommand
	assert_true(order != null)
	if order == null:
		return
	assert_true(order.rally.is_equal_approx(rally))
	assert_true(order.point.is_equal_approx(destination))
	await _turn(owner, 1)
	assert_eq(hero.order, SimSquad.Order.RETREAT)
	assert_true(hero.order_point.is_equal_approx(rally))
	assert_eq(hero.order_queue.size(), 1)
	if hero.order_queue.size() == 1:
		assert_eq(hero.order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)
		assert_true(hero.order_queue[0].point.is_equal_approx(destination))
	await _turn(owner, 1, 5)
	assert_true(hero.anchor.distance_to(rally) < initial.distance_to(rally))
	for _i in 40:
		if hero.order == SimSquad.Order.ATTACK_MOVE:
			break
		await _turn(owner, 1, 10)
	assert_eq(hero.order, SimSquad.Order.ATTACK_MOVE)
	assert_true(hero.order_point.is_equal_approx(destination))
	assert_true(hero.order_queue.is_empty())


func _order_button(action: StringName) -> void:
	var button: Button = scene._hud.panel._buttons[action]
	assert_true(button.is_visible_in_tree() and not button.disabled, String(action))
	button.pressed.emit()
