class_name OptionsPopup
extends Window

signal changed

var options: GameOptions
var _language := OptionButton.new()
var _scale := OptionButton.new()
var _difficulty := OptionButton.new()
var _captions := CheckButton.new()
var _palette := CheckButton.new()
var _fps := CheckButton.new()
var _frames := OptionButton.new()
var _tutorial := CheckButton.new()
var _oaths: Array[CheckButton] = []
var _talk := OptionButton.new()
var _meta := CheckButton.new()
var _mumble := CheckButton.new()
var _aware := CheckButton.new()
var _volumes: Array[HSlider] = []
var _window := OptionButton.new()
var _confine := CheckButton.new()
var _hints := CheckButton.new()
var _selected_oaths: int = 0
var _awards := AcceptDialog.new()


func build(state: GameOptions) -> void:
	options = state
	title = tr("Game options")
	size = Vector2i(500, 640)
	close_requested.connect(_cancel)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: StringName in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 18)
	scroll.add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 7)
	margin.add_child(body)
	_picker(body, "Language", _language, ["English", "Русский"], int(state.language == "ru"))
	_picker(body, "Interface scale", _scale, ["85%", "100%", "115%", "130%"], state.interface_scale)
	_picker(
		body,
		"Campaign challenge",
		_difficulty,
		["Story", "Standard difficulty", "Hard"],
		state.challenge + 1
	)
	_picker(
		body,
		"Frame limit",
		_frames,
		["Monitor (V-Sync)", "60", "120", "144", "240", "Unlimited"],
		state.frame_limit
	)
	_frames.tooltip_text = "Fewer frames per second keep the computer cooler and quieter."
	_toggle(body, _fps, "Show frames per second", state.show_fps)
	_fps.tooltip_text = "A counter in the top right corner: how smoothly the game runs here."
	_picker(
		body, "Window", _window, ["Windowed", "Full screen", "Borderless"], int(state.window_mode)
	)
	_toggle(body, _confine, "Keep the cursor in the window (edge scrolling)", state.confine_cursor)
	var names: Array[String] = ["Volume", "Music", "Effects", "Voices"]
	for i in names.size():
		_volumes.append(_slider(body, names[i], state.volumes[i], i))
	_toggle(body, _captions, "Sound captions", state.captions)
	_toggle(body, _tutorial, "Show the tutorial", not state.tutorial_done)
	_toggle(body, _hints, "Hints at first sight (pause the battle)", state.battle_hints)
	_hints.tooltip_text = "Switching them on again shows every hint once more."
	_toggle(body, _palette, "Blue and orange teams", state.color_safe)
	_picker(body, "Soldier chatter", _talk, ["Off", "Rare", "Normal", "All"], state.talk_intensity)
	_talk.tooltip_text = "Speech bubbles over the soldiers. Words still move morale when hidden."
	_toggle(body, _meta, "Soldiers may wink at the player", state.talk_meta)
	_toggle(body, _mumble, "Soldiers mumble their lines", state.talk_voices)
	_mumble.tooltip_text = "Bubbles are spoken in made-up words, heard when zoomed in."
	_toggle(body, _aware, "Self-aware soldiers affect morale", state.awareness)
	_aware.tooltip_text = "A rule of new battles: rare soldiers notice that they are drawn."
	_selected_oaths = state.oaths
	for i in 3:
		var toggle := CheckButton.new()
		var labels: Array[String] = ["Two fronts", "Night raids", "Dread"]
		_toggle(body, toggle, labels[i], (state.oaths & (1 << i)) != 0)
		toggle.toggled.connect(_set_oath.bind(1 << i))
		_oaths.append(toggle)
	_difficulty.item_selected.connect(_lock_oaths)
	_lock_oaths(_difficulty.selected)
	_awards.exclusive = false
	add_child(_awards)
	var award_button := Button.new()
	award_button.text = "Achievements"
	award_button.pressed.connect(_show_awards)
	body.add_child(award_button)
	var apply_button := Button.new()
	apply_button.text = "Apply"
	apply_button.pressed.connect(_save)
	body.add_child(apply_button)
	hide()


func _set_oath(enabled: bool, flag: int) -> void:
	_selected_oaths = (_selected_oaths | flag) if enabled else (_selected_oaths & ~flag)


func _lock_oaths(index: int) -> void:
	for i in _oaths.size():
		var flag := 1 << i
		var forced := index == 2 and (flag & AssaultDirector.HARD_OATHS) != 0
		_oaths[i].disabled = forced
		_oaths[i].set_pressed_no_signal(forced or (_selected_oaths & flag) != 0)


func _show_awards() -> void:
	_awards.title = tr("Achievements")
	_awards.dialog_text = PlatformProgress.listing()
	_awards.popup_centered(Vector2i(530, 630))


## Restores the saved volumes (the sliders play them live) and closes without saving.
func _cancel() -> void:
	for i in _volumes.size():
		_volumes[i].set_value_no_signal(options.volumes[i])
	options.apply_audio()
	hide()


func _preview_volume(value: float, index: int) -> void:
	var bus := AudioServer.get_bus_index(GameOptions.VOLUME_BUSES[index])
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, GameOptions.volume_db(roundi(value)))
		AudioServer.set_bus_mute(bus, roundi(value) <= 0)


func _save() -> void:
	for i in _volumes.size():
		options.volumes[i] = roundi(_volumes[i].value)
	options.window_mode = _window.selected as GameOptions.WindowMode
	options.confine_cursor = _confine.button_pressed
	if _hints.button_pressed and not options.battle_hints:
		options.seen_hints.clear()  # switched on again: every hint once more
	options.battle_hints = _hints.button_pressed
	options.language = "ru" if _language.selected == 1 else "en"
	options.interface_scale = _scale.selected
	options.challenge = _difficulty.selected - 1
	options.frame_limit = _frames.selected
	options.show_fps = _fps.button_pressed
	options.captions = _captions.button_pressed
	options.tutorial_done = not _tutorial.button_pressed
	options.color_safe = _palette.button_pressed
	options.talk_intensity = _talk.selected
	options.talk_meta = _meta.button_pressed
	options.talk_voices = _mumble.button_pressed
	options.awareness = _aware.button_pressed
	options.oaths = _selected_oaths
	options.save_local()
	TranslationServer.set_locale(options.language)
	title = tr("Game options")
	changed.emit()
	hide()


static func _picker(
	body: VBoxContainer, title_text: String, picker: OptionButton, items: Array, index: int
) -> void:
	var row := HBoxContainer.new()
	body.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.custom_minimum_size.x = 220.0
	row.add_child(label)
	for item: String in items:
		picker.add_item(item)
	picker.select(index)
	row.add_child(picker)


func _slider(body: VBoxContainer, title_text: String, value: int, index: int) -> HSlider:
	var row := HBoxContainer.new()
	body.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.custom_minimum_size.x = 220.0
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 5
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var shown := Label.new()
	shown.custom_minimum_size.x = 48.0
	shown.text = "%d%%" % value
	row.add_child(shown)
	slider.value_changed.connect(func(v: float) -> void: shown.text = "%d%%" % roundi(v))
	slider.value_changed.connect(_preview_volume.bind(index))
	return slider


static func _toggle(body: VBoxContainer, button: CheckButton, text: String, value: bool) -> void:
	button.text = text
	button.button_pressed = value
	body.add_child(button)
