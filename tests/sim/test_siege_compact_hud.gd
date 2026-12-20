extends TestCase
## Compact siege panels free the field without taking away tactical controls.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _battle: BattleSession


func test_desktop_siege_folds_secondary_controls_and_preserves_orders() -> void:
	await _start(false)
	var hud := _battle._hud
	assert_true(hud.bar.is_expanded(), "the morning opens with the full command panel")
	assert_false(hud.actions.more.visible, "the morning keeps the full toolbar")
	var full := hud.bar.size
	await _begin_fight()
	assert_true(hud.bar.size.y < full.y * 0.45, "the closed bar gives the field back")
	assert_true(hud.bar.size.x < full.x * 0.5, "the closed bar ends after the tabs")
	assert_true(hud.actions.more.is_visible_in_tree())
	assert_true(hud.actions.pause_button.is_visible_in_tree())
	assert_true(hud.actions.speed_buttons[0].is_visible_in_tree())
	assert_true(hud.campaign_panel._gold.is_visible_in_tree())
	assert_true(hud.campaign_panel._details.folded)
	assert_false(hud.stats_panel._body.is_visible_in_tree())

	var commands := _battle.replay.commands.size()
	_click(hud.bar._section_buttons[CommandBar.ORDERS])
	await _play(2)
	assert_true(hud.bar.is_expanded())
	assert_true(hud.panel.is_visible_in_tree())
	assert_true(hud.bar.size.y < full.y, "the expanded combat panel stays shorter than in prep")
	_key(KEY_ESCAPE)
	await _play(2)
	assert_false(hud.bar.is_expanded())
	assert_false(hud.menu.visible, "Esc closes the drawer before opening the pause menu")
	assert_true(tree.root.gui_get_focus_owner() == null, "hidden tabs do not trap keyboard focus")
	_key(KEY_E)
	await _play(2)
	assert_true(hud.bar.is_expanded(), "E still switches to the next available section")
	assert_eq(hud.bar.current, &"army")
	_click(hud.bar._fold)
	await _play(2)
	assert_false(hud.bar.is_expanded())

	_click(hud.actions.more)
	await _play(2)
	var more := hud.actions.more.get_popup()
	assert_true(more.visible)
	assert_eq(more.item_count, 5)
	more.id_pressed.emit(1)
	more.hide()
	await _play(2)
	assert_true(hud.options_popup.visible, "the compact entry opens the existing settings")
	assert_eq(_battle.replay.commands.size(), commands, "GUI clicks do not reach the field")
	assert_true(InputMap.has_action(&"bug_report"), "the F9 action is unchanged")
	await _stop()


func test_touch_siege_keeps_primary_hit_targets_and_reopens_the_panel() -> void:
	await _start(true)
	await _begin_fight()
	var hud := _battle._hud
	assert_true(hud.touch.is_visible_in_tree())
	assert_true(hud.actions.more.is_visible_in_tree())
	assert_true(hud.actions.more.size.y >= 80.0)
	assert_false(hud.bar.visible)
	var commands := _battle.replay.commands.size()
	_click(hud.touch._army)
	await _play(2)
	assert_true(hud.bar.is_visible_in_tree())
	assert_eq(hud.bar.current, &"army")
	_click(hud.touch._army)
	await _play(2)
	assert_false(hud.bar.visible)
	assert_eq(_battle.replay.commands.size(), commands)
	for child in hud.touch._row.get_children():
		var button := child as Button
		assert_true(button.size.y >= 144.0, "touch hit areas do not shrink with desktop chrome")
	await _stop()


func _start(mobile: bool) -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	var hud := _battle._hud
	hud.mobile_controls = mobile
	hud.options.window_mode = GameOptions.WindowMode.WINDOWED
	hud.options.confine_cursor = false
	hud.options.tutorial_done = true
	tree.root.add_child(_battle)
	await _play(3)
	hud.menu.hide()
	_battle._story.profile = StoryProfile.new()
	_battle._story.profile.name = "compact_siege_hud_test"
	_battle._story.request("deploy", "raven_keep")
	await _play(3)


func _begin_fight() -> void:
	_battle.ticker.paused = true
	_battle._hud.campaign_panel._advance.pressed.emit()
	await _play(4)
	assert_eq(_battle._campaign.state.phase, CampaignState.Phase.ASSAULT)


func _click(button: BaseButton) -> void:
	var at := button.get_global_transform_with_canvas() * (button.size * 0.5)
	var hover := InputEventMouseMotion.new()
	hover.position = at
	hover.device = InputEvent.DEVICE_ID_EMULATION
	tree.root.push_input(hover, true)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = at
		event.device = InputEvent.DEVICE_ID_EMULATION
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		tree.root.push_input(event, true)


func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		tree.root.push_input(event, true)


func _stop() -> void:
	_battle.queue_free()
	await frames(3)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if DisplayServer.get_name() == "headless":
			_battle.call("_on_frame_pre_draw")
