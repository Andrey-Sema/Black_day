extends TestCase
## Bindings are persisted atomically and invalid files leave the defaults active.

const TEST_PATH: String = "user://test_stage3_input.cfg"


func test_rebind_persists_and_conflict_does_not_replace_the_map() -> void:
	var config := InputConfig.new(TEST_PATH)
	config.reset()
	var replacement := InputEventKey.new()
	replacement.physical_keycode = KEY_Y
	assert_eq(config.rebind(&"formation_square", replacement), "")
	assert_true(InputMap.action_has_event(&"formation_square", replacement))
	var reread := InputConfig.new(TEST_PATH)
	assert_eq(reread.load_bindings(), "")
	assert_true(InputMap.action_has_event(&"formation_square", replacement))
	assert_false(reread.rebind(&"pause", replacement).is_empty())
	assert_false(InputMap.action_has_event(&"pause", replacement))
	assert_eq(reread.reset(), "")
	assert_false(InputMap.action_has_event(&"formation_square", replacement))
	DirAccess.remove_absolute(TEST_PATH)


func test_invalid_file_restores_default_bindings_as_a_unit() -> void:
	var raw := ConfigFile.new()
	raw.set_value("bindings", "formation_square", {"key": KEY_Y})
	raw.set_value("bindings", "pause", {"key": "broken"})
	raw.save(TEST_PATH)
	var config := InputConfig.new(TEST_PATH)
	assert_false(config.load_bindings().is_empty())
	var defaults := InputEventKey.new()
	defaults.physical_keycode = KEY_V
	assert_true(InputMap.action_has_event(&"formation_square", defaults))
	DirAccess.remove_absolute(TEST_PATH)


func test_exact_rebound_chord_beats_plain_key_action() -> void:
	var config := InputConfig.new(TEST_PATH)
	config.reset()
	var chord := InputEventKey.new()
	chord.physical_keycode = KEY_F
	chord.ctrl_pressed = true
	assert_eq(config.rebind(&"formation_square", chord), "")
	chord.pressed = true
	assert_eq(InputConfig.action_pressed(chord), &"formation_square")
	chord.ctrl_pressed = false
	assert_eq(InputConfig.action_pressed(chord), &"focus_selection")
	config.reset()
	DirAccess.remove_absolute(TEST_PATH)
