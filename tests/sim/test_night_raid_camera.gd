extends TestCase
## Use the campaign raid button and the real battlefield input path, including in the
## headless suite. With a window, also exercise camera panning from the cursor edge.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _battle: BattleSession
var _hud: BattleHud
var _camera: BattleCamera
var _has_display := DisplayServer.get_name() != "headless"


func test_the_raid_controls_leave_room_for_edge_panning() -> void:
	await _open_night_raid()
	if _hud.reinforce.visible:
		# The expedition role picker owns its own hidden PopupMenu scrollbar.
		# Check the actual night-raid roster, not the first internal scroll in the tree.
		var scrollbar := _hud.reinforce._scroll.get_v_scroll_bar()
		assert_true(scrollbar.is_visible_in_tree(), "the hires list can scroll")
		for scale in GameOptions.SCALES.size():
			_hud.options.interface_scale = scale
			_hud.call("_scale_overlay")
			await _play(3)
			var right_edge := tree.root.get_visible_rect().end.x
			var zone_start := right_edge - BattleCamera.EDGE_ZONE
			var scroll_rect := _rect(scrollbar)
			var side_rect := _rect(_hud.side_menu)
			assert_true(scroll_rect.end.x <= zone_start, "raid scrollbar at scale %d" % scale)
			assert_true(
				side_rect.end.x <= zone_start, "side orders at scale %d: %s" % [scale, side_rect]
			)
			if _has_display:
				await _pan_right_at(Vector2(right_edge - 20.0, scroll_rect.get_center().y))
				await _pan_right_at(Vector2(right_edge - 5.0, side_rect.position.y + 35.0))
	_battle.queue_free()
	await frames(3)


func test_panning_survives_raid_pause_menu_drag_release_and_phase_change() -> void:
	await _open_night_raid()
	_tap(KEY_SPACE)
	await _play(3)
	assert_true(_battle.ticker.paused, "Space tactically paused the raid")
	await _keyboard_pan(KEY_D, 1.0, "camera pans during tactical pause")
	_tap(KEY_ESCAPE)
	await _play(3)
	assert_true(_hud.menu.visible and _hud.menu.mode == GameMenu.Mode.PAUSE)
	await _keyboard_pan(KEY_D, 0.0, "camera stays put under the pause menu")
	_tap(KEY_ESCAPE)
	await _play(3)
	assert_false(_hud.menu.visible)
	assert_true(_battle.ticker.paused, "closing the menu preserves tactical pause")
	await _keyboard_pan(KEY_A, -1.0, "camera pans left after closing the menu")
	if _hud.reinforce.visible:
		await _release_over_raid_panel()
	var phase := _battle._campaign.state.phase
	if phase == CampaignState.Phase.RAID:
		await _finish_raid()
	_battle.queue_free()
	await frames(3)


func _open_night_raid() -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_hud = _battle._hud
	_hud.menu.allow_quit = false
	_hud.options.window_mode = GameOptions.WindowMode.WINDOWED
	_hud.options.confine_cursor = false
	_hud.options.battle_hints = false
	tree.root.add_child(_battle)
	if _has_display:
		tree.root.size = Vector2i(1280, 720)
		tree.root.position = Vector2i(20, 20)
		tree.root.grab_focus()
	await _play(3)
	_hud.menu.choose(&"commander")
	_battle._story.open = false
	_battle.scenario = 0
	_battle.call("_new_battle")
	_battle._campaign.state.phase = CampaignState.Phase.NIGHT
	_battle._campaign.state.oaths = AssaultDirector.Oath.NIGHT_RAIDS
	_battle.call("_open_scenario")
	await _play(3)
	var advance: Button = _hud.campaign_panel.get("_advance")
	assert_true(advance.is_visible_in_tree(), "campaign night offers the raid")
	_click(_rect(advance).get_center())
	await _play(5)
	assert_eq(_battle._campaign.state.phase, CampaignState.Phase.RAID)
	assert_true(_battle.world.commander != null and _battle.world.commander.raid)
	assert_true(_hud.reinforce.visible, "the real raid opens the reinforcement panel")
	_camera = _battle._camera


func _release_over_raid_panel() -> void:
	var origin := tree.root.get_visible_rect().get_center() + Vector2(0.0, 25.0)
	var over_panel := _rect(_hud.reinforce).get_center()
	var gestures: BattleSandboxInput = _battle.get("_battle_input")
	_pointer(InputEventMouseMotion.new(), origin)
	for button: MouseButton in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_mouse(origin, button, true)
		await _play(2)
		assert_true(gestures.is_dragging(), "the drag started on the battlefield")
		_pointer(InputEventMouseMotion.new(), over_panel)
		_mouse(over_panel, button, false)
		await _play(2)
		assert_false(gestures.is_dragging(), "release over the raid GUI clears the drag")


func _finish_raid() -> void:
	var raid := _battle.world
	var time := raid.tick
	_tap(KEY_SPACE)
	await _play(3)
	assert_false(_battle.ticker.paused, "Space resumed the battle")
	# Fast-forward the real raid between jobs, without changing the match or its replay.
	_battle.runner.collect()
	while raid.tick < raid.siege.assault_end and raid.get_winner() == SimWorld.NO_WINNER:
		raid.step()
	await _play(3)
	assert_true(raid.tick > time, "simulation advanced after resuming")
	assert_true(
		_battle._campaign.state.phase in [CampaignState.Phase.NIGHT, CampaignState.Phase.DEFEAT],
		"the campaign settled the raid"
	)
	assert_false(_hud.reinforce.visible, "settling the raid hides reinforcement controls")
	await _keyboard_pan(KEY_D, 1.0, "the camera still pans after the phase transition")


func _pan_right_at(point: Vector2) -> void:
	tree.root.warp_mouse(point)
	await _play(2)
	_camera.center_on(_camera.field.get_center())
	var before := _camera.position.x
	await _play(3)
	assert_true(_camera.position.x > before, "the pointer pans from the edge at %s" % point)
	tree.root.warp_mouse(tree.root.get_visible_rect().get_center())
	await _play(2)


func _keyboard_pan(key: Key, direction: float, message: String) -> void:
	var before := _camera.position.x
	_key(key, true)
	await _play(3)
	_key(key, false)
	if is_zero_approx(direction):
		assert_near(_camera.position.x, before, 0.01, message)
	else:
		assert_true((_camera.position.x - before) * direction > 0.0, message)


func _tap(key: Key) -> void:
	_key(key, true)
	_key(key, false)


func _key(key: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _click(at: Vector2) -> void:
	_pointer(InputEventMouseMotion.new(), at)
	_mouse(at, MOUSE_BUTTON_LEFT, true)
	_mouse(at, MOUSE_BUTTON_LEFT, false)


func _mouse(at: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	_pointer(event, at)


func _pointer(event: InputEventMouse, at: Vector2) -> void:
	event.position = tree.root.get_stretch_transform() * at
	event.global_position = event.position
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _play(count: int) -> void:
	for i in count:
		await _frame()
	# Keys and clicks wait in a queue while the background job owns the world. On a busy
	# machine that job outlasts a few frames, so let the queued input apply before checking.
	var spare := 600
	while spare > 0 and _input_pending():
		await _frame()
		spare -= 1


func _frame() -> void:
	await tree.process_frame
	if not _has_display and is_instance_valid(_battle):
		_battle.call("_on_frame_pre_draw")


func _input_pending() -> bool:
	if not is_instance_valid(_battle):
		return false
	var input: Object = _battle.get("_battle_input")
	if input == null:
		return false
	var pending: Array = input.get("_pending_input")
	return not pending.is_empty()


static func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)
