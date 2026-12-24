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


func test_defaults_and_pending_changes_without_saving() -> void:
	var state := GameOptions.load_local(TEMP_OPTIONS)
	state.show_fps = true
	state.talk_intensity = 0
	state.language = "ru"
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(state)
	popup.open()
	assert_false(popup.has_changes(), "the saved values are shown")
	popup._reset_defaults()
	assert_true(popup.has_changes())
	assert_false(popup._fps.button_pressed, "defaults hide the frame counter")
	assert_eq(popup._talk.selected, GameOptions.new().talk_intensity)
	assert_eq(popup._language.selected, 1, "the language stays")
	assert_true(state.show_fps, "nothing is saved before Apply")
	popup._cancel()
	popup.open()
	assert_false(popup.has_changes(), "Back restores the saved values")
	popup.free()
	DirAccess.remove_absolute(TEMP_OPTIONS)


func test_ground_detail_is_offered_on_a_computer() -> void:
	var state := GameOptions.load_local(TEMP_OPTIONS)
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(state)
	popup.open()
	assert_true(popup._ground != null, "the desktop screen tab lists ground detail")
	assert_eq(popup._ground.selected, 0, "full ground until the player lowers it")
	popup._ground.select(1)
	assert_true(popup.has_changes())
	popup._save()
	assert_eq(state.desktop_ground_detail, 1)
	assert_eq(state.android_ground_detail, 1, "the phone's choice is left alone")
	assert_eq(state.ground_detail(), 0.75)
	assert_eq(GameOptions.load_local(TEMP_OPTIONS).desktop_ground_detail, 1, "saved to disk")
	popup.free()
	DirAccess.remove_absolute(TEMP_OPTIONS)


func test_a_click_on_a_switch_row_flips_it_unless_locked() -> void:
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(GameOptions.new())
	popup.open()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var before := popup._fps.button_pressed
	popup._rows[popup._fps].gui_input.emit(click)
	assert_eq(popup._fps.button_pressed, not before, "the words of a row flip its switch")
	popup._difficulty.select(2)
	popup._difficulty.item_selected.emit(2)
	var dread := popup._oaths[2]
	assert_true(dread.disabled and dread.button_pressed, "Hard forces Dread")
	popup._rows[dread].gui_input.emit(click)
	assert_true(dread.button_pressed, "a locked oath stays on")
	assert_true(popup._rows[dread].modulate.a < 1.0, "and its row is dimmed")
	popup.free()


func test_native_tactics_picker_round_trip() -> void:
	var options := GameOptions.new()
	options.apply({})
	assert_eq(options.enemy_tactics, 0)
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(options)
	popup.open()
	assert_eq(popup._tactics.item_count, 3)
	for index in range(3):
		assert_false(popup._tactics.get_item_tooltip(index).is_empty())
	popup._tactics.select(2)
	assert_true(popup.has_changes())
	var draft := GameOptions.new()
	popup._write(draft)
	var restored := GameOptions.new()
	restored.apply(draft.snapshot())
	assert_eq(restored.enemy_tactics, 2)
	assert_eq(options.enemy_tactics, 0)
	popup.free()


func test_structure_debris_slider_persists_and_defaults_to_normal() -> void:
	var legacy := GameOptions.new()
	legacy.apply({"language": "en"})
	assert_eq(legacy.structure_debris_level, 1)
	legacy.apply({"structure_debris_level": -4})
	assert_eq(legacy.structure_debris_level, 0)
	legacy.apply({"structure_debris_level": 9})
	assert_eq(legacy.structure_debris_level, 2)
	var state := GameOptions.load_local(TEMP_OPTIONS)
	state.structure_debris_level = 1
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(state)
	popup.open()
	var slider := popup._structure_debris
	assert_eq(slider.min_value, 0.0)
	assert_eq(slider.max_value, 2.0)
	assert_eq(slider.step, 1.0)
	assert_eq(slider.tick_count, 3)
	assert_eq(slider.value, 1.0)
	assert_false(popup.has_changes())
	slider.value = 2
	assert_true(popup.has_changes())
	popup._save()
	assert_eq(state.structure_debris_level, 2)
	assert_eq(GameOptions.load_local(TEMP_OPTIONS).structure_debris_level, 2)
	popup.open()
	slider.value = 0
	popup._cancel()
	assert_eq(state.structure_debris_level, 2)
	popup.open()
	popup._reset_defaults()
	assert_eq(slider.value, 1.0)
	popup._save()
	assert_eq(GameOptions.load_local(TEMP_OPTIONS).structure_debris_level, 1)
	popup.open()
	slider.value = 0
	popup._save()
	assert_eq(GameOptions.load_local(TEMP_OPTIONS).structure_debris_level, 0)
	popup.free()
	DirAccess.remove_absolute(TEMP_OPTIONS)


func test_actual_battle_graphics_apply_updates_the_live_structure_layer() -> void:
	var state := GameOptions.load_local(TEMP_OPTIONS)
	state.structure_debris_level = 1
	var packed := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	var scene := packed.instantiate() as BattleSession
	scene._hud.options = state
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await frames(3)
	var popup := scene._hud.options_popup
	var layer := scene._feedback._damage_debris
	assert_eq(layer.level, 1)
	for level: int in [2, 0, 1]:
		popup.open()
		popup._structure_debris.value = level
		assert_eq(layer.level, state.structure_debris_level, "not applied until Apply")
		popup._save()
		await frames(1)
		assert_eq(layer.level, level, "existing graphics callback applies the level")
		assert_eq(GameOptions.load_local(TEMP_OPTIONS).structure_debris_level, level)
	scene.queue_free()
	await frames(3)
	DirAccess.remove_absolute(TEMP_OPTIONS)


func test_battle_health_bars_show_until_switched_off() -> void:
	var state := GameOptions.load_local(TEMP_OPTIONS)
	assert_true(state.battle_bars, "shown by default")
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(state)
	popup.open()
	popup._bars.button_pressed = false
	assert_true(popup.has_changes())
	popup._save()
	assert_false(GameOptions.load_local(TEMP_OPTIONS).battle_bars, "saved to disk")
	popup.free()
	DirAccess.remove_absolute(TEMP_OPTIONS)
