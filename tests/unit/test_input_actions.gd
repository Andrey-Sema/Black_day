extends TestCase
## The default shortcuts resolve through Godot's action map.


func test_controls_have_default_bindings() -> void:
	var actions: Array[StringName] = [
		&"select",
		&"order",
		&"add_to_selection",
		&"group_assign",
		&"pause",
		&"focus_selection",
		&"formation_line",
		&"formation_column",
		&"formation_wedge",
		&"formation_square",
		&"stance_aggressive",
		&"stance_defensive",
		&"stance_hold",
		&"fire_at_will",
		&"fire_volley",
		&"fire_hold_fire",
		&"bug_report",
		&"restart_battle",
		&"toggle_debug",
		&"pan_up",
		&"pan_down",
		&"pan_left",
		&"pan_right",
		&"zoom_in",
		&"zoom_out",
	]
	for group in range(1, 10):
		actions.append(StringName("group_%d" % group))
	for speed in range(1, 4):
		actions.append(StringName("speed_%d" % speed))
	for action in actions:
		assert_true(InputMap.has_action(action), "%s is registered" % action)
		if InputMap.has_action(action):
			assert_false(InputMap.action_get_events(action).is_empty(), "%s has a binding" % action)


func test_speed_and_group_shortcuts_can_share_a_digit() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_1
	event.pressed = true
	assert_true(event.is_action_pressed(&"group_1", false, true))
	assert_false(event.is_action_pressed(&"speed_1", false, true))

	event.ctrl_pressed = true
	assert_true(event.is_action_pressed(&"group_1"))
	assert_false(event.is_action_pressed(&"speed_1", false, true))

	event.ctrl_pressed = false
	event.alt_pressed = true
	assert_true(event.is_action_pressed(&"speed_1", false, true))
	assert_false(event.is_action_pressed(&"group_1", false, true))
