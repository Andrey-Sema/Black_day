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
	var receiver: BattleSandboxInput = _battle.get("_battle_input")
	assert_true(receiver._confirmed_until > Time.get_ticks_msec(), "the accepted tap is marked")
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
	receiver.watch_touch(TOUCH_EVENTS.contact(0, center + Vector2(10, 0), false))
	await _play(2)
	assert_false(receiver._touch.active())
	assert_eq(_battle.replay.commands.size(), count, "no world order leaked through the UI")
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER, "the canceled touch leaves the order armed")
	await _stop()


func test_second_finger_on_minimap_does_not_confirm_an_order() -> void:
	var original_size := tree.root.size
	tree.root.size = Vector2i(1920, 1080)
	await _start()
	_army(1)
	await _play(2)
	var hud := _battle._hud
	var at := tree.root.get_visible_rect().get_center()
	var map := hud.minimap
	var on_map := map.get_global_transform_with_canvas() * (map.size * 0.5)
	var move: Button = hud.touch._move
	var on_move := move.get_global_transform_with_canvas() * (move.size * 0.5)
	_native_touch(TOUCH_EVENTS.contact(0, on_move, true))
	_native_touch(TOUCH_EVENTS.contact(0, on_move, false))
	await _play(2)
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER, "the engine's touch emulation reaches GUI")
	var before := _battle.replay.commands.size()
	_native_touch(TOUCH_EVENTS.contact(0, at, true))
	await _play(2)
	assert_eq(_battle.replay.commands.size(), before)
	_native_touch(TOUCH_EVENTS.contact(1, on_map, true))
	await _play(2)
	_native_touch(TOUCH_EVENTS.contact(0, at, false))
	_native_touch(TOUCH_EVENTS.contact(1, on_map, false))
	await _play(2)
	assert_eq(_battle.replay.commands.size(), before, "mixed HUD/field touch is not an order")
	assert_eq(hud.touch.mode, TouchBar.Mode.ORDER)
	_native_touch(TOUCH_EVENTS.contact(0, at, true))
	_native_touch(TOUCH_EVENTS.contact(0, at, false))
	await _play(2)
	assert_eq(_battle.replay.commands.size(), before + 1, "a fresh field tap still works")
	assert_eq(hud.touch.mode, TouchBar.Mode.CAMERA)
	await _stop()
	tree.root.size = original_size


func test_second_finger_on_roster_does_not_confirm_rally() -> void:
	var original_size := tree.root.size
	tree.root.size = Vector2i(1920, 1080)
	await _start(0)
	var hud := _battle._hud
	var tray := hud.squad_tray
	assert_true(tray.is_visible_in_tree() and not tray._by_id.is_empty())
	if tray.is_visible_in_tree() and not tray._by_id.is_empty():
		var card: Button = tray._by_id[tray._by_id.keys()[0]]
		var on_card := card.get_global_transform_with_canvas() * (card.size * 0.5)
		var orders: BattleOrders = _battle.get("_orders")
		_battle.selection.clear()
		orders.armed_action = &"set_rally_point"
		hud.touch.arm_order()
		await _play(2)
		var original := orders.rally
		var at := tree.root.get_visible_rect().get_center()
		_native_touch(TOUCH_EVENTS.contact(0, at, true))
		_native_touch(TOUCH_EVENTS.contact(1, on_card, true))
		assert_true(tray._pointer_id == 1, "the second finger reached the real roster card")
		await _play(2)
		_native_touch(TOUCH_EVENTS.contact(0, at, false))
		_native_touch(TOUCH_EVENTS.contact(1, on_card, false))
		await _play(2)
		assert_eq(orders.rally, original, "a roster finger suppresses a field tap")
		assert_eq(hud.touch.mode, TouchBar.Mode.ORDER)
	await _stop()
	tree.root.size = original_size


func _native_touch(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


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


func test_short_formation_explains_refusal_without_recording_an_order() -> void:
	await _start()
	_army(1)
	await _play(2)
	var touch := _battle._hud.touch
	touch._formation.pressed.emit()
	_tap(tree.root.get_visible_rect().get_center())
	await _play(2)
	assert_eq(touch._hint.text, "Drag farther to set a formation.")
	assert_eq(touch.mode, TouchBar.Mode.FORMATION, "the player can retry the gesture")
	assert_true(_battle.replay.commands.is_empty())
	await _stop()


func test_master_buttons_recruit_and_place_building_through_the_viewport() -> void:
	await _start(0)
	var hud := _battle._hud
	var state := _battle._campaign.state
	var opening := state.roster.size()
	_gui_tap(hud.touch._army)
	await _play(2)
	assert_true(hud.bar.visible and hud.bar.current == &"army")
	var hire: Button
	for tile in hud.campaign_panel._hire_buttons:
		if tile.is_visible_in_tree() and not tile.disabled:
			hire = tile
			break
	assert_true(hire != null, "at least one recruit can be bought")
	if hire != null:
		_gui_tap(hire)
		await _play(3)
		assert_eq(state.roster.size(), opening + 1)
	_gui_tap(hud.touch._build)
	await _play(2)
	assert_true(hud.bar.visible and hud.bar.section_of(hud.bar.current) == &"build")
	_gui_tap(hud.bar._tab_buttons[&"keep"])
	await _play(2)
	assert_eq(hud.bar.current, &"keep")
	var work: Button
	var kind := ""
	for tile in hud.campaign_panel._building_tiles:
		var offer := str(tile.get_meta("building", ""))
		if not tile.disabled and offer != "castle" and state.building_count(offer) == 0:
			work = tile
			kind = offer
			break
	assert_true(work != null, "an unbuilt building tile is available")
	if work != null:
		_gui_tap(work)
		await _play(2)
		var requests: SiegeRequests = _battle.get("_siege_requests")
		assert_true(requests.placing.active and not hud.bar.visible)
		assert_eq(hud.touch._back.text, "Cancel")
		var at := _visible_build_site()
		assert_true(at.is_finite(), "a free house site sits inside the visible field")
		if at.is_finite():
			var count := state.building_count(kind)
			_tap(at)
			await _play(3)
			assert_eq(state.building_count(kind), count + 1)
			assert_false(requests.placing.active, "ordinary buildings are a one-shot action")
			var gold := state.gold
			_tap(at)
			await _play(3)
			assert_eq(state.building_count(kind), count + 1, "double tap cannot overlap buildings")
			assert_eq(state.gold, gold, "failed placement does not charge again")
	await _stop()


func test_landscape_cutout_offsets_main_panel_and_minimap() -> void:
	await _start()
	var hud := _battle._hud
	var area := hud._overlay.size
	hud.touch.layout_safe(
		area, hud.bar, hud.minimap, Rect2(Vector2(100, 0), area - Vector2(164, 42))
	)
	assert_near(hud.bar.offset_left, 108.0)
	assert_near(hud.minimap.offset_right, -72.0)
	assert_near(hud.touch.offset_bottom, -50.0)
	await _stop()


func test_landscape_cutout_protects_top_controls() -> void:
	var original_size := tree.root.size
	tree.root.size = Vector2i(1280, 720)
	await _start(0)
	var hud := _battle._hud
	hud.options.interface_scale = GameOptions.SCALES.size() - 1
	hud.options_popup.changed.emit()
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(2400, 1080), Vector2i(2048, 1536)]:
		tree.root.size = size
		await _play(2)
		var cutout := Rect2(Vector2(96, 40), hud._overlay.size - Vector2(192, 64))
		hud._layout_mobile_safe(cutout)
		await _play(2)
		var safe := hud._overlay.get_global_transform_with_canvas() * cutout
		var phase := str(size)
		assert_true(safe.encloses(_rect(hud.status)), "status clears the left and top: " + phase)
		assert_true(
			safe.encloses(_rect(hud.campaign_panel)), "campaign controls clear notch: " + phase
		)
		for child in hud.actions.get_children():
			var button := child as Button
			if button != null and button.is_visible_in_tree():
				assert_true(safe.encloses(_rect(button)), button.text + " clears notch: " + phase)
		assert_true(safe.encloses(_rect(hud._right)), "siege controls clear notch: " + phase)
		assert_true(safe.encloses(_rect(hud.minimap)), "minimap clears the right: " + phase)
		assert_true(safe.encloses(_rect(hud.squad_tray)), "roster clears both sides: " + phase)
		assert_true(safe.encloses(_rect(hud.touch._row)), "touch row clears notch: " + phase)
	await _stop()
	tree.root.size = original_size


func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)


func _visible_build_site() -> Vector2:
	var area := tree.root.get_visible_rect()
	var canvas := _battle.get_global_transform_with_canvas()
	for y in range(320, int(area.size.y * 0.69), 20):
		for x in range(450, int(area.size.x * 0.75), 20):
			var screen := Vector2(x, y)
			var field := BuildPlacement.field_point(canvas.affine_inverse() * screen)
			var siege := _battle.world.siege
			if not siege.fortress.courtyard_bounds().has_point(field):
				continue
			if CampaignBuildings.blocker(siege, field).is_empty():
				return screen
	return Vector2.INF


func _gui_tap(button: Button) -> void:
	var at := button.get_global_transform_with_canvas() * (button.size * 0.5)
	var hover := InputEventMouseMotion.new()
	hover.position = at
	hover.device = InputEvent.DEVICE_ID_EMULATION
	_send(hover)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.device = InputEvent.DEVICE_ID_EMULATION
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		_send(event)


func _start(scenario: int = 3) -> void:
	_battle = SCENE.instantiate() as BattleSession
	_battle._hud.mobile_controls = true
	_battle._hud.options.window_mode = GameOptions.WindowMode.WINDOWED
	_battle._hud.options.confine_cursor = false
	tree.root.add_child(_battle)
	_battle._hud.menu.hide()
	_battle._story.open = false
	_battle.scenario = scenario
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
