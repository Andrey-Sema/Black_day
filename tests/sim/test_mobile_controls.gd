extends TestCase
## Exercise the battle scene with viewport touch events and the same GUI buttons as Android.

const SCENE := preload("res://scenes/sandbox/battle_sandbox.tscn")
const TOUCH_EVENTS := preload("res://tests/unit/test_touch_gesture.gd")

var _battle: BattleSession


func test_arm_order_then_tap_and_leave_desktop_shortcuts_alone() -> void:
	await _start()
	var hud := _battle._hud
	assert_true(hud.touch.visible)
	assert_false(hud.bar.visible, "the large panel starts closed")
	_army(1)
	var center := tree.root.get_visible_rect().get_center()
	var count := _battle.replay.commands.size()
	_tap(center)
	await _play(2)
	assert_eq(_battle.replay.commands.size(), count, "an unarmed tap is not a command")
	_army(1)
	await _play(2)
	hud.touch._move.pressed.emit()
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER)
	assert_eq(hud.touch._back.text, "Cancel", "the active mode has a visible exit")
	_tap(center)
	await _play(3)
	assert_eq(_battle.replay.commands.size(), count + 1, "armed destination reaches the replay")
	assert_eq(hud.touch.mode, TouchBar.Mode.CAMERA, "an order is one-shot")
	assert_eq(hud.touch._back.text, "Back / Menu")
	assert_true(InputMap.has_action(&"order"), "desktop input map is untouched")
	await _stop()


func test_swipe_pinch_and_ui_release_do_not_submit_orders() -> void:
	await _start()
	_army(1)
	await _play(2)
	var hud := _battle._hud
	var center := tree.root.get_visible_rect().get_center()
	var count := _battle.replay.commands.size()
	var before := _battle._camera.position
	_send(TOUCH_EVENTS.contact(0, center, true))
	_send(TOUCH_EVENTS.drag(0, center + Vector2(90, 0)))
	_send(TOUCH_EVENTS.contact(0, center + Vector2(90, 0), false))
	await _play(2)
	assert_true(_battle._camera.position.distance_to(before) > 20.0)
	var zoom := _battle._camera.zoom.x
	_send(TOUCH_EVENTS.contact(0, center, true))
	_send(TOUCH_EVENTS.contact(1, center + Vector2(80, 0), true))
	_send(TOUCH_EVENTS.drag(1, center + Vector2(100, 0)))
	_send(TOUCH_EVENTS.contact(1, center + Vector2(100, 0), false))
	_send(TOUCH_EVENTS.contact(0, center, false))
	await _play(2)
	assert_true(_battle._camera.zoom.x > zoom)
	hud.touch._move.pressed.emit()
	var receiver: BattleSandboxInput = _battle.get("_battle_input")
	_send(TOUCH_EVENTS.contact(0, center, true))
	# Simulates GUI swallowing the release after the window's _input stage.
	receiver.watch_touch_release(TOUCH_EVENTS.contact(0, center + Vector2(10, 0), false))
	await _play(2)
	assert_false(receiver._touch.active())
	assert_eq(_battle.replay.commands.size(), count, "no world order leaked through the UI")
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER, "the canceled touch leaves the order armed")
	await _stop()


func test_formation_and_collapsible_master_panel() -> void:
	await _start()
	var hud := _battle._hud
	hud.touch.panel_requested.emit(&"orders")
	assert_true(hud.bar.visible)
	hud.touch.panel_requested.emit(&"orders")
	assert_false(hud.bar.visible)
	_army(2)
	await _play(2)
	hud.touch._formation.pressed.emit()
	var center := tree.root.get_visible_rect().get_center()
	_send(TOUCH_EVENTS.contact(0, center - Vector2(0, 90), true))
	_send(TOUCH_EVENTS.drag(0, center + Vector2(0, 90)))
	_send(TOUCH_EVENTS.contact(0, center + Vector2(0, 90), false))
	await _play(3)
	assert_true(not _battle.replay.commands.is_empty())
	if not _battle.replay.commands.is_empty():
		assert_true(_battle.replay.commands.back() is FormLineCommand)
	await _stop()


func test_rally_has_a_touch_target_with_no_squads_selected() -> void:
	await _start()
	var hud := _battle._hud
	var orders: BattleOrders = _battle.get("_orders")
	var original := orders.rally
	_battle.selection.clear()
	hud.touch.panel_requested.emit(&"orders")
	hud.action_requested.emit(&"set_rally_point")
	await _play(2)
	assert_false(hud.bar.visible)
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER)
	assert_false(hud.touch._move.disabled)
	var before := _battle.replay.commands.size()
	_tap(tree.root.get_visible_rect().get_center())
	await _play(2)
	assert_true(orders.rally.distance_to(original) > 1.0)
	assert_eq(_battle.replay.commands.size(), before, "setting a local rally is not a command")
	assert_eq(hud.touch.mode, TouchBar.Mode.CAMERA)
	await _stop()


func test_mobile_controls_fit_and_do_not_overlap_lower_panels() -> void:
	await _start()
	var hud := _battle._hud
	var area := tree.root.get_visible_rect()
	var row := hud.touch._row
	var row_rect := row.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, row.size)
	var minimap := hud.minimap
	var map_rect := minimap.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, minimap.size)
	assert_true(area.encloses(row_rect), "the complete hit area is inside the viewport")
	assert_false(row_rect.intersects(map_rect), "the minimap is above the controls")
	for child in row.get_children():
		var button := child as Button
		assert_true(button.size.y >= 144.0, "large target in the design coordinate space")
	await _stop()


func test_focus_loss_discards_queued_field_click_and_aim() -> void:
	await _start()
	_army(1)
	await _play(2)
	var hud := _battle._hud
	var orders: BattleOrders = _battle.get("_orders")
	var receiver: BattleSandboxInput = _battle.get("_battle_input")
	var point := tree.root.get_visible_rect().get_center()
	orders.armed_action = &"set_rally_point"
	hud.touch.arm_order()
	_tap(point)
	_battle.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_true(receiver._pending_input.is_empty(), "old touches must not cross an app switch")
	assert_eq(orders.armed_action, &"", "the hidden pointer order is canceled too")
	await _play(2)
	assert_eq(hud.touch.mode, TouchBar.Mode.CAMERA)
	await _stop()


func _start() -> void:
	_battle = SCENE.instantiate() as BattleSession
	_battle._hud.mobile_controls = true
	_battle._hud.options.window_mode = GameOptions.WindowMode.WINDOWED
	_battle._hud.options.confine_cursor = false
	tree.root.add_child(_battle)
	_battle._hud.menu.hide()
	_battle._story.open = false
	_battle.scenario = 3
	_battle.call("_new_battle")
	_battle.ticker.paused = true
	await _play(3)


func _stop() -> void:
	_battle.queue_free()
	await frames(3)


func _army(amount: int) -> void:
	var ids: PackedInt32Array = []
	for squad in _battle.world.squads:
		if squad.team == 0:
			ids.append(squad.id)
			if ids.size() == amount:
				break
	assert_eq(ids.size(), amount)
	_battle.selection.select_ids(ids)


func _tap(at: Vector2) -> void:
	_send(TOUCH_EVENTS.contact(0, at, true))
	_send(TOUCH_EVENTS.contact(0, at, false))


func _send(event: InputEvent) -> void:
	tree.root.push_input(event, true)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if DisplayServer.get_name() == "headless":
			_battle.call("_on_frame_pre_draw")
