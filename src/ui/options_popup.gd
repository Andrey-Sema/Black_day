class_name OptionsPopup
extends Window

signal changed

enum Consent { IDLE, FIRST, SECOND }

const TARGET_SIZE := Vector2i(740, 720)
const COVER := preload("res://assets/art/ui/title/title_backdrop_mobile.png")
const PAGE_TITLES: Array[String] = ["Graphics", "Sound", "System"]
const OATH_NAMES: Array[String] = ["Two fronts", "Night raids", "Dread"]
const GOLD := Color("e3c795")
const MUTED := Color("adbac3")
const LINE := Color("8d714a")

var options: GameOptions
var _language := OptionButton.new()
var _scale := OptionButton.new()
var _difficulty := OptionButton.new()
var _captions := CheckButton.new()
var _palette := CheckButton.new()
var _fps := CheckButton.new()
var _frames := OptionButton.new()
## Android only (built with the graphics page there).
var _ground: OptionButton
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
var _tabs := TabContainer.new()
var _profane := CheckButton.new()
var _consent := ConfirmationDialog.new()
var _consent_step := Consent.IDLE
var _draft_profane: bool = false


func build(state: GameOptions) -> void:
	options = state
	title = tr("Game options")
	size = TARGET_SIZE
	unresizable = true
	close_requested.connect(_cancel)
	if get_parent() != null:
		get_parent().get_viewport().size_changed.connect(_fit_visible)
	var surface := PanelContainer.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.add_theme_stylebox_override("panel", _plate(Color("161c23"), LINE, 12))
	add_child(surface)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	surface.add_child(layout)
	_add_cover(layout)
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_alignment = TabBar.ALIGNMENT_CENTER
	_tabs.add_theme_stylebox_override("panel", _plate(Color("10151c"), Color("48464a"), 0))
	_tabs.add_theme_stylebox_override("tab_selected", _plate(Color("3a3028"), LINE, 10))
	_tabs.add_theme_stylebox_override(
		"tab_unselected", _plate(Color("202933"), Color("4d5661"), 10)
	)
	_tabs.add_theme_color_override("font_selected_color", GOLD)
	layout.add_child(_tabs)
	_build_graphics(_page("Graphics"), state)
	_build_sound(_page("Sound"), state)
	_build_system(_page("System"), state)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 8)
	layout.add_child(footer)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(110, 40)
	back.pressed.connect(_cancel)
	footer.add_child(back)
	var apply_button := Button.new()
	apply_button.text = "Apply"
	apply_button.custom_minimum_size = Vector2(110, 40)
	apply_button.add_theme_stylebox_override("normal", _plate(Color("55412b"), LINE, 4))
	apply_button.add_theme_stylebox_override("hover", _plate(Color("725632"), GOLD, 4))
	apply_button.pressed.connect(_save)
	footer.add_child(apply_button)
	_awards.exclusive = false
	add_child(_awards)
	_consent.exclusive = true
	_consent.confirmed.connect(_confirm_profane)
	_consent.canceled.connect(_cancel_profane)
	add_child(_consent)
	hide()


func open() -> void:
	_restore()
	title = tr("Game options")
	for i in PAGE_TITLES.size():
		_tabs.set_tab_title(i, tr(PAGE_TITLES[i]))
	# Embedded coordinates use the game's logical canvas, not physical screen pixels.
	# Avoid the engine popup's physical screen clamp on low-resolution displays.
	if is_embedded():
		transient = true
		_fit_embedded()
		show()
	else:
		popup_centered_clamped(TARGET_SIZE, 0.94)


func _fit_visible() -> void:
	if visible and is_embedded():
		_fit_embedded()


func _fit_embedded() -> void:
	var bounds := Rect2i(get_parent().get_viewport().get_visible_rect())
	size = TARGET_SIZE.min(Vector2i(Vector2(bounds.size) * 0.94))
	position = bounds.position + Vector2i(Vector2(bounds.size - size) * 0.5)


func _add_cover(layout: VBoxContainer) -> void:
	var header := Control.new()
	header.custom_minimum_size.y = 85
	layout.add_child(header)
	var art := TextureRect.new()
	art.texture = COVER
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(art)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color("0b1119b8")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var label := Label.new()
	label.text = "Game options"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", GOLD)
	header.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _page(caption: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = caption
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: StringName in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	scroll.add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	margin.add_child(body)
	return body


func _build_graphics(body: VBoxContainer, state: GameOptions) -> void:
	_heading(body, "Display and interface")
	_picker(body, "Interface scale", _scale, ["85%", "100%", "115%", "130%"], state.interface_scale)
	_picker(
		body, "Window", _window, ["Windowed", "Full screen", "Borderless"], int(state.window_mode)
	)
	if OS.has_feature("android"):
		_picker(
			body,
			"Frame limit",
			_frames,
			["System default", "30", "60", "90"],
			state.android_frame_limit
		)
		_frames.tooltip_text = "A frame limit may reduce heat and battery use."
		_ground = OptionButton.new()
		_picker(body, "Ground detail", _ground, ["Full", "75%", "50%"], state.android_ground_detail)
		_ground.tooltip_text = "Lower ground detail paints the terrain faster on a phone."
	else:
		_picker(
			body,
			"Frame limit",
			_frames,
			["Monitor (V-Sync)", "60", "120", "144", "240", "Unlimited"],
			state.frame_limit
		)
		_frames.tooltip_text = "Fewer frames per second keep the computer cooler and quieter."
	_toggle(body, _fps, "Show frames per second", state.show_fps)
	_toggle(body, _palette, "Blue and orange teams", state.color_safe)
	_window.disabled = OS.has_feature("mobile")
	_frames.disabled = OS.has_feature("mobile") and not OS.has_feature("android")


func _build_sound(body: VBoxContainer, state: GameOptions) -> void:
	_heading(body, "Audio levels")
	var names: Array[String] = ["Volume", "Music", "Effects", "Voices"]
	for i in names.size():
		_volumes.append(_slider(body, names[i], state.volumes[i], i))
	_toggle(body, _captions, "Sound captions", state.captions)
	_toggle(body, _mumble, "Soldiers mumble their lines", state.talk_voices)
	_mumble.tooltip_text = "Bubbles are spoken in made-up words, heard when zoomed in."


func _build_system(body: VBoxContainer, state: GameOptions) -> void:
	_heading(body, "Campaign and controls")
	_picker(body, "Language", _language, ["English", "Русский"], int(state.language == "ru"))
	_picker(
		body,
		"Campaign challenge",
		_difficulty,
		["Story", "Standard difficulty", "Hard"],
		state.challenge + 1
	)
	_toggle(body, _confine, "Keep the cursor in the window (edge scrolling)", state.confine_cursor)
	_confine.disabled = OS.has_feature("mobile")
	_toggle(body, _tutorial, "Show the tutorial", not state.tutorial_done)
	_toggle(body, _hints, "Hints at first sight (pause the battle)", state.battle_hints)
	_hints.tooltip_text = "Switching them on again shows every hint once more."
	_selected_oaths = state.oaths
	for i in OATH_NAMES.size():
		var toggle := CheckButton.new()
		_toggle(body, toggle, OATH_NAMES[i], (state.oaths & (1 << i)) != 0)
		toggle.toggled.connect(_set_oath.bind(1 << i))
		_oaths.append(toggle)
	_difficulty.item_selected.connect(_lock_oaths)
	_lock_oaths(_difficulty.selected)
	_heading(body, "Soldier dialogue")
	_picker(body, "Soldier chatter", _talk, ["Off", "Rare", "Normal", "All"], state.talk_intensity)
	_talk.tooltip_text = "Speech bubbles over the soldiers. Words still move morale when hidden."
	_toggle(body, _meta, "Soldiers may wink at the player", state.talk_meta)
	_toggle(body, _aware, "Self-aware soldiers affect morale", state.awareness)
	_aware.tooltip_text = "A rule of new battles: rare soldiers notice that they are drawn."
	_draft_profane = state.profane_dialogue
	_toggle(body, _profane, "Allow partially censored profanity", _draft_profane)
	_profane.toggled.connect(_request_profane)
	var hint := Label.new()
	hint.text = "Optional strong language in soldier dialogue. Off by default."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", MUTED)
	body.add_child(hint)
	var award_button := Button.new()
	award_button.text = "Achievements"
	award_button.pressed.connect(_show_awards)
	body.add_child(award_button)


static func _heading(body: VBoxContainer, key: String) -> void:
	var label := Label.new()
	label.text = key
	label.add_theme_color_override("font_color", GOLD)
	label.add_theme_font_size_override("font_size", 20)
	body.add_child(label)


static func _plate(color: Color, edge: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = padding
	style.content_margin_right = padding
	style.content_margin_top = padding
	style.content_margin_bottom = padding
	return style


func _request_profane(enabled: bool) -> void:
	if not enabled:
		_draft_profane = false
		_cancel_profane()
		return
	_profane.set_pressed_no_signal(false)
	_consent_step = Consent.FIRST
	_show_consent(false)


func _show_consent(final_step: bool) -> void:
	_consent.title = tr("Strong language")
	_consent.dialog_text = (
		tr("Confirm again: show partially censored swear words in soldier dialogue?")
		if final_step
		else tr("This adds partially censored swear words to soldier dialogue. Continue?")
	)
	_consent.ok_button_text = tr("Enable") if final_step else tr("Continue")
	_consent.cancel_button_text = tr("Back")
	_consent.popup_centered_clamped(Vector2i(430, 160), 0.92)
	_consent.get_cancel_button().grab_focus()


func _confirm_profane() -> void:
	if _consent_step == Consent.FIRST:
		_consent_step = Consent.SECOND
		call_deferred("_show_second_confirmation")
	elif _consent_step == Consent.SECOND:
		_consent_step = Consent.IDLE
		_draft_profane = true
		_profane.set_pressed_no_signal(true)


func _show_second_confirmation() -> void:
	if _consent_step == Consent.SECOND and visible:
		_show_consent(true)


func _cancel_profane() -> void:
	_consent_step = Consent.IDLE
	_consent.hide()
	_profane.set_pressed_no_signal(_draft_profane)


func _restore() -> void:
	_draft_profane = options.profane_dialogue
	_cancel_profane()
	_language.select(int(options.language == "ru"))
	_scale.select(options.interface_scale)
	_difficulty.select(options.challenge + 1)
	_frames.select(
		options.android_frame_limit if OS.has_feature("android") else options.frame_limit
	)
	if _ground != null:
		_ground.select(options.android_ground_detail)
	_window.select(int(options.window_mode))
	_talk.select(options.talk_intensity)
	_fps.set_pressed_no_signal(options.show_fps)
	_confine.set_pressed_no_signal(options.confine_cursor)
	_captions.set_pressed_no_signal(options.captions)
	_tutorial.set_pressed_no_signal(not options.tutorial_done)
	_hints.set_pressed_no_signal(options.battle_hints)
	_palette.set_pressed_no_signal(options.color_safe)
	_meta.set_pressed_no_signal(options.talk_meta)
	_mumble.set_pressed_no_signal(options.talk_voices)
	_aware.set_pressed_no_signal(options.awareness)
	_selected_oaths = options.oaths
	_lock_oaths(_difficulty.selected)
	for i in _volumes.size():
		_volumes[i].value = options.volumes[i]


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
	_awards.popup_centered_clamped(Vector2i(530, 630), 0.92)


## Restores the saved volumes (the sliders play them live) and closes without saving.
func _cancel() -> void:
	_restore()
	options.apply_audio()
	hide()


func _preview_volume(value: float, index: int) -> void:
	var bus := AudioServer.get_bus_index(GameOptions.VOLUME_BUSES[index])
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, GameOptions.volume_db(roundi(value)))
		AudioServer.set_bus_mute(bus, roundi(value) <= 0)


func _save() -> void:
	if _consent_step != Consent.IDLE:
		return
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
	if OS.has_feature("android"):
		options.android_frame_limit = _frames.selected
		if _ground != null:
			options.android_ground_detail = _ground.selected
	else:
		options.frame_limit = _frames.selected
	options.show_fps = _fps.button_pressed
	options.captions = _captions.button_pressed
	options.tutorial_done = not _tutorial.button_pressed
	options.color_safe = _palette.button_pressed
	options.talk_intensity = _talk.selected
	options.talk_meta = _meta.button_pressed
	options.talk_voices = _mumble.button_pressed
	options.profane_dialogue = _draft_profane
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
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	for item: String in items:
		picker.add_item(item)
	picker.select(index)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(picker)


func _slider(body: VBoxContainer, title_text: String, value: int, index: int) -> HSlider:
	var row := HBoxContainer.new()
	body.add_child(row)
	var label := Label.new()
	label.text = title_text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 5
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size.x = 85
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
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = text
	button.custom_minimum_size.y = 34
	button.button_pressed = value
	body.add_child(button)
