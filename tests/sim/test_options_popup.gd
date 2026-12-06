extends TestCase

const TEMP_OPTIONS := "user://test-options-popup.json"


func test_options_tabs_and_sizing() -> void:
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(GameOptions.new())
	popup.open()
	assert_eq(popup._tabs.get_tab_count(), 3)
	assert_true(popup.unresizable)
	assert_true(popup.visible)
	if popup.is_embedded():
		var bounds := Rect2i(tree.root.get_visible_rect())
		var expected := OptionsPopup.TARGET_SIZE.min(Vector2i(Vector2(bounds.size) * 0.94))
		assert_eq(popup.size, expected, "logical size must not collapse to a physical pixel")
		assert_true(bounds.encloses(Rect2i(popup.position, popup.size)))
	popup.free()


func test_profanity_requires_two_confirmations_and_apply() -> void:
	var legacy := GameOptions.new()
	legacy.apply({"talk_voices": true, "talk_intensity": 3})
	assert_false(legacy.profane_dialogue, "old options are off by default")
	var state := GameOptions.load_local(TEMP_OPTIONS)
	state.profane_dialogue = false
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(state)
	popup.open()
	popup._profane.button_pressed = true
	assert_eq(popup._consent_step, OptionsPopup.Consent.FIRST)
	popup._consent.confirmed.emit()
	assert_eq(popup._consent_step, OptionsPopup.Consent.SECOND)
	assert_false(popup._profane.button_pressed)
	popup._save()
	assert_false(state.profane_dialogue, "no save in the middle of confirmation")
	popup._consent.canceled.emit()
	assert_false(popup._profane.button_pressed)
	popup._profane.button_pressed = true
	popup._consent.confirmed.emit()
	popup._consent.confirmed.emit()
	assert_true(popup._profane.button_pressed)
	assert_false(state.profane_dialogue)
	popup._save()
	assert_true(GameOptions.load_local(TEMP_OPTIONS).profane_dialogue)
	popup.open()
	popup._profane.button_pressed = false
	popup._cancel()
	assert_true(state.profane_dialogue, "cancel restores the saved choice")
	popup.open()
	popup._profane.button_pressed = false
	popup._save()
	assert_false(GameOptions.load_local(TEMP_OPTIONS).profane_dialogue)
	popup.free()
	DirAccess.remove_absolute(TEMP_OPTIONS)
