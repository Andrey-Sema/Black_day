extends TestCase
## The default shortcuts resolve through Godot's action map.


func test_controls_have_default_bindings() -> void:
	for action: StringName in InputConfig.ACTIONS:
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
