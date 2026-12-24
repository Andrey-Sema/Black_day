class_name OptionsPopup
extends Window
## Game options in three pages (graphics, sound, system). Every setting is a row: its name and
## a line on what it does on the left, the control on the right; a click anywhere on a switch
## row flips the switch. Nothing is saved until Apply; Back restores the saved values (the
## volume sliders play live). Defaults puts the controls back to a fresh game's values,
## keeping the language and the tutorial as they are.

signal changed

enum Consent { IDLE, FIRST, SECOND }

const TARGET_SIZE := Vector2i(820, 740)
const PAGE_TITLES: Array[String] = ["Graphics", "Sound", "System"]
const OATH_NAMES: Array[String] = ["Two fronts", "Night raids", "Dread"]
const OATH_HINTS: Array[String] = [
	"Oath: every wave also climbs a second wall section.",
	"Oath: the enemy raids during the night.",
	"Oath: undead wights replace the enemy reserve.",
]
const VOLUME_NAMES: Array[String] = ["Volume", "Music", "Effects", "Voices"]
const GOLD := UiTheme.GOLD
const MUTED := UiTheme.MUTED
const LINE := Color("8d714a")
const CONTROL_WIDTH: float = OptionRows.CONTROL_WIDTH
const BARS_HINT := "Over walls, engines and soldiers. Preparations always show the fortress's."
const NATIVE_HINT := "Battles the new core admits run on it; the rest stay on the old simulation."

var options: GameOptions
var _language := OptionButton.new()
var _scale := OptionButton.new()
var _difficulty := OptionButton.new()
var _tactics := OptionButton.new()
var _captions := CheckButton.new()
var _palette := CheckButton.new()
var _fps := CheckButton.new()
var _bars := CheckButton.new()
var _frames := OptionButton.new()
var _ground := OptionButton.new()
var _structure_debris := HSlider.new()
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
var _native := CheckButton.new()
var _selected_oaths: int = 0
var _awards := AcceptDialog.new()
var _tabs := TabContainer.new()
var _profane := CheckButton.new()
var _consent := ConfirmationDialog.new()
var _consent_step := Consent.IDLE
var _draft_profane: bool = false
var _pending := Label.new()
var _apply := Button.new()
var _rows: Dictionary[Control, Control] = {}


func build(state: GameOptions) -> void:
	options = state
	title = tr("Game options")
	size = TARGET_SIZE
	unresizable = true
	borderless = true
	close_requested.connect(_cancel)
	if get_parent() != null:
		get_parent().get_viewport().size_changed.connect(_fit_visible)
	var surface := PanelContainer.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := UiTheme.plate(UiTheme.SURFACE, LINE, 0.0, 10)
	frame.border_width_top = 2
	surface.add_theme_stylebox_override("panel", frame)
	add_child(surface)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 0)
	surface.add_child(layout)
	OptionRows.add_cover(layout, _cancel)
	var margin := MarginContainer.new()
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: StringName in [&"margin_left", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 16)
	margin.add_theme_constant_override(&"margin_top", 10)
	layout.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_alignment = TabBar.ALIGNMENT_CENTER
	column.add_child(_tabs)
	_build_graphics(_page("Graphics"), state)
	_build_sound(_page("Sound"), state)
	_build_system(_page("System"), state)
	_add_footer(column)
	_awards.exclusive = false
	add_child(_awards)
	_consent.exclusive = true
	_consent.confirmed.connect(_confirm_profane)
	_consent.canceled.connect(_cancel_profane)
	add_child(_consent)
	_watch_changes()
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
	_apply.grab_focus.call_deferred()


func _fit_visible() -> void:
	if visible and is_embedded():
		_fit_embedded()


func _fit_embedded() -> void:
	var bounds := Rect2i(get_parent().get_viewport().get_visible_rect())
	size = TARGET_SIZE.min(Vector2i(Vector2(bounds.size) * 0.94))
	position = bounds.position + Vector2i(Vector2(bounds.size - size) * 0.5)


func _add_footer(column: VBoxContainer) -> void:
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	column.add_child(footer)
	var defaults := Button.new()
	defaults.text = "Defaults"
	defaults.tooltip_text = "Put every setting back as in a new game (the language stays)."
	defaults.custom_minimum_size = Vector2(120, 42)
	defaults.pressed.connect(_reset_defaults)
	footer.add_child(defaults)
	_pending.text = "Unsaved changes"
	_pending.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pending.add_theme_color_override("font_color", UiTheme.ACCENT)
	_pending.add_theme_font_size_override("font_size", 14)
	_pending.modulate.a = 0.0
	footer.add_child(_pending)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(120, 42)
	back.pressed.connect(_cancel)
	footer.add_child(back)
	_apply.text = "Apply"
	_apply.custom_minimum_size = Vector2(140, 42)
	UiTheme.primary(_apply)
	_apply.pressed.connect(_save)
	footer.add_child(_apply)


func _page(caption: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = caption
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: StringName in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 12)
	scroll.add_child(margin)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	margin.add_child(body)
	return body


func _build_graphics(body: VBoxContainer, state: GameOptions) -> void:
	OptionRows.add_heading(body, "Display and interface")
	_picker(
		body,
		"Interface scale",
		"Size of the buttons and text.",
		_scale,
		["85%", "100%", "115%", "130%"],
		state.interface_scale
	)
	_picker(
		body,
		"Window",
		"A window, the full screen, or a borderless window over the whole screen.",
		_window,
		["Windowed", "Full screen", "Borderless"],
		int(state.window_mode)
	)
	if OS.has_feature("android"):
		_picker(
			body,
			"Frame limit",
			"A frame limit may reduce heat and battery use.",
			_frames,
			["System default", "30", "60", "90"],
			state.android_frame_limit
		)
		_picker(
			body,
			"Ground detail",
			"Lower ground detail paints the terrain faster on a phone.",
			_ground,
			["Full", "75%", "50%"],
			state.android_ground_detail
		)
	else:
		_picker(
			body,
			"Frame limit",
			"Fewer frames per second keep the computer cooler and quieter.",
			_frames,
			["Monitor (V-Sync)", "60", "120", "144", "240", "Unlimited"],
			state.frame_limit
		)
		_picker(
			body,
			"Ground detail",
			"Lower ground detail paints the terrain faster on integrated graphics.",
			_ground,
			["Full", "75%", "50%"],
			state.desktop_ground_detail
		)
	OptionRows.add_debris_slider(body, _structure_debris, state.structure_debris_level)
	_toggle(body, _native, "C++ battle core (experimental)", NATIVE_HINT, state.native_battles)
	OptionRows.add_heading(body, "Readability")
	_toggle(body, _fps, "Show frames per second", "A small counter in the corner.", state.show_fps)
	_toggle(body, _bars, "Health bars in battle", BARS_HINT, state.battle_bars)
	_toggle(
		body,
		_palette,
		"Blue and orange teams",
		"Team colours that stay apart for colour-blind players.",
		state.color_safe
	)
	_window.disabled = OS.has_feature("mobile")
	_frames.disabled = OS.has_feature("mobile") and not OS.has_feature("android")


func _build_sound(body: VBoxContainer, state: GameOptions) -> void:
	OptionRows.add_heading(body, "Audio levels")
	for i in VOLUME_NAMES.size():
		_volumes.append(_slider(body, VOLUME_NAMES[i], state.volumes[i], i))
	OptionRows.add_heading(body, "Speech and captions")
	_toggle(
		body,
		_captions,
		"Sound captions",
		"Words on the screen for the important sounds.",
		state.captions
	)
	_toggle(
		body,
		_mumble,
		"Soldiers mumble their lines",
		"Bubbles are spoken in made-up words, heard when zoomed in.",
		state.talk_voices
	)


func _build_system(body: VBoxContainer, state: GameOptions) -> void:
	OptionRows.add_heading(body, "Campaign and controls")
	_picker(
		body,
		"Language",
		"The language of the menus, the story and the soldiers.",
		_language,
		["English", "Русский"],
		int(state.language == "ru")
	)
	_picker(
		body,
		"Campaign challenge",
		"How hard the battles of a campaign are.",
		_difficulty,
		["Story", "Standard difficulty", "Hard"],
		state.challenge + 1
	)
	_rows[_tactics] = OptionRows.enemy_tactics(body, _tactics, state.enemy_tactics)
	_toggle(
		body,
		_confine,
		"Keep the cursor in the window (edge scrolling)",
		"The map scrolls when the cursor touches the edge of the window.",
		state.confine_cursor
	)
	_confine.disabled = OS.has_feature("mobile")
	_toggle(
		body,
		_tutorial,
		"Show the tutorial",
		"The lessons of the first morning are shown again.",
		not state.tutorial_done
	)
	_toggle(
		body,
		_hints,
		"Hints at first sight (pause the battle)",
		"Switching them on again shows every hint once more.",
		state.battle_hints
	)
	OptionRows.add_heading(body, "Oaths")
	var note := Label.new()
	note.text = "The Hard challenge and the Oathbound difficulty force Two fronts and Dread."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", MUTED)
	note.add_theme_font_size_override("font_size", 14)
	body.add_child(note)
	_selected_oaths = state.oaths
	for i in OATH_NAMES.size():
		var toggle := CheckButton.new()
		_toggle(body, toggle, OATH_NAMES[i], OATH_HINTS[i], (state.oaths & (1 << i)) != 0)
		toggle.toggled.connect(_set_oath.bind(1 << i))
		_oaths.append(toggle)
	_difficulty.item_selected.connect(_lock_oaths)
	_lock_oaths(_difficulty.selected)
	OptionRows.add_heading(body, "Soldier dialogue")
	_picker(
		body,
		"Soldier chatter",
		"Speech bubbles over the soldiers. Words still move morale when hidden.",
		_talk,
		["Off", "Rare", "Normal", "All"],
		state.talk_intensity
	)
	_toggle(
		body,
		_meta,
		"Soldiers may wink at the player",
		"Rare lines that know they are in a game.",
		state.talk_meta
	)
	_toggle(
		body,
		_aware,
		"Self-aware soldiers affect morale",
		"A rule of new battles: rare soldiers notice that they are drawn.",
		state.awareness
	)
	_draft_profane = state.profane_dialogue
	_toggle(
		body,
		_profane,
		"Allow partially censored profanity",
		"Optional strong language in soldier dialogue. Off by default.",
		_draft_profane
	)
	_profane.toggled.connect(_request_profane)
	OptionRows.add_heading(body, "Progress")
	var award_button := Button.new()
	award_button.text = "Show"
	award_button.custom_minimum_size = Vector2(CONTROL_WIDTH * 0.6, 38.0)
	award_button.pressed.connect(_show_awards)
	_row(body, "Achievements", "What you have earned so far.", award_button)


func _row(body: VBoxContainer, title_text: String, hint: String, control: Control) -> void:
	_rows[control] = OptionRows.add_row(body, title_text, hint, control)


func _picker(
	body: VBoxContainer,
	title_text: String,
	hint: String,
	picker: OptionButton,
	items: Array,
	index: int
) -> void:
	_rows[picker] = OptionRows.add_picker(body, title_text, hint, picker, items, index)


func _slider(body: VBoxContainer, title_text: String, value: int, index: int) -> HSlider:
	var slider := OptionRows.add_slider(body, title_text, value)
	slider.value_changed.connect(_preview_volume.bind(index))
	return slider


func _toggle(
	body: VBoxContainer, button: CheckButton, text: String, hint: String, value: bool
) -> void:
	_rows[button] = OptionRows.add_toggle(body, button, text, hint, value)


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
		_mark_pending()


func _show_second_confirmation() -> void:
	if _consent_step == Consent.SECOND and visible:
		_show_consent(true)


func _cancel_profane() -> void:
	_consent_step = Consent.IDLE
	_consent.hide()
	_profane.set_pressed_no_signal(_draft_profane)
	_mark_pending()


func _restore() -> void:
	_show_values(options)
	_draft_profane = options.profane_dialogue
	_cancel_profane()


## Shows [param source] in the controls (the profanity draft is handled by the caller).
func _show_values(source: GameOptions) -> void:
	_language.select(int(source.language == "ru"))
	_scale.select(source.interface_scale)
	_difficulty.select(source.challenge + 1)
	_tactics.select(source.enemy_tactics)
	_frames.select(source.android_frame_limit if OS.has_feature("android") else source.frame_limit)
	_ground.select(
		source.android_ground_detail if OS.has_feature("android") else source.desktop_ground_detail
	)
	_structure_debris.value = source.structure_debris_level
	_window.select(int(source.window_mode))
	_talk.select(source.talk_intensity)
	_fps.set_pressed_no_signal(source.show_fps)
	_bars.set_pressed_no_signal(source.battle_bars)
	_confine.set_pressed_no_signal(source.confine_cursor)
	_captions.set_pressed_no_signal(source.captions)
	_tutorial.set_pressed_no_signal(not source.tutorial_done)
	_hints.set_pressed_no_signal(source.battle_hints)
	_native.set_pressed_no_signal(source.native_battles)
	_palette.set_pressed_no_signal(source.color_safe)
	_meta.set_pressed_no_signal(source.talk_meta)
	_mumble.set_pressed_no_signal(source.talk_voices)
	_aware.set_pressed_no_signal(source.awareness)
	_selected_oaths = source.oaths
	_lock_oaths(_difficulty.selected)
	for i in _volumes.size():
		_volumes[i].value = source.volumes[i]
	_mark_pending()


func _reset_defaults() -> void:
	if _consent_step != Consent.IDLE:
		return
	var fresh := GameOptions.new()
	fresh.language = options.language
	fresh.tutorial_done = options.tutorial_done
	_show_values(fresh)
	_draft_profane = fresh.profane_dialogue
	_profane.set_pressed_no_signal(_draft_profane)
	_mark_pending()


func _set_oath(enabled: bool, flag: int) -> void:
	_selected_oaths = (_selected_oaths | flag) if enabled else (_selected_oaths & ~flag)


func _lock_oaths(index: int) -> void:
	for i in _oaths.size():
		var flag := 1 << i
		var forced := index == 2 and (flag & AssaultDirector.HARD_OATHS) != 0
		_oaths[i].disabled = forced
		_oaths[i].set_pressed_no_signal(forced or (_selected_oaths & flag) != 0)
		if _rows.has(_oaths[i]):
			_rows[_oaths[i]].modulate.a = 0.6 if forced else 1.0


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
	_write(options)
	options.save_local()
	TranslationServer.set_locale(options.language)
	title = tr("Game options")
	_mark_pending()
	changed.emit()
	hide()


## Copies the controls into [param target].
func _write(target: GameOptions) -> void:
	for i in _volumes.size():
		target.volumes[i] = roundi(_volumes[i].value)
	target.window_mode = _window.selected as GameOptions.WindowMode
	target.confine_cursor = _confine.button_pressed
	if _hints.button_pressed and not target.battle_hints:
		target.seen_hints.clear()  # switched on again: every hint once more
	target.battle_hints = _hints.button_pressed
	target.native_battles = _native.button_pressed
	target.language = "ru" if _language.selected == 1 else "en"
	target.interface_scale = _scale.selected
	target.challenge = _difficulty.selected - 1
	target.enemy_tactics = _tactics.selected
	if OS.has_feature("android"):
		target.android_frame_limit = _frames.selected
		target.android_ground_detail = _ground.selected
	else:
		target.frame_limit = _frames.selected
		target.desktop_ground_detail = _ground.selected
	target.structure_debris_level = roundi(_structure_debris.value)
	target.show_fps = _fps.button_pressed
	target.battle_bars = _bars.button_pressed
	target.captions = _captions.button_pressed
	target.tutorial_done = not _tutorial.button_pressed
	target.color_safe = _palette.button_pressed
	target.talk_intensity = _talk.selected
	target.talk_meta = _meta.button_pressed
	target.talk_voices = _mumble.button_pressed
	target.profane_dialogue = _draft_profane
	target.awareness = _aware.button_pressed
	target.oaths = _selected_oaths


## True when the controls differ from the saved options.
func has_changes() -> bool:
	if options == null:
		return false
	var draft := GameOptions.new()
	draft.apply(options.snapshot())
	_write(draft)
	return draft.snapshot() != options.snapshot()


func _mark_pending() -> void:
	_pending.modulate.a = 1.0 if has_changes() else 0.0


func _watch_changes() -> void:
	var refresh := func(_value: Variant = null) -> void: _mark_pending.call_deferred()
	for picker: OptionButton in [
		_language, _scale, _difficulty, _tactics, _frames, _talk, _window, _ground
	]:
		picker.item_selected.connect(refresh)
	var switches: Array[CheckButton] = [
		_captions, _palette, _fps, _bars, _tutorial, _meta, _mumble, _aware, _confine, _hints
	]
	switches.append_array(_oaths)
	for toggle: CheckButton in switches:
		toggle.toggled.connect(refresh)
	_structure_debris.value_changed.connect(refresh)
	for slider: HSlider in _volumes:
		slider.value_changed.connect(refresh)
