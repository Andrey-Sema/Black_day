class_name InputBindingsWindow
extends Window
## A modal settings list. Captured keys stay in this window.

## Headings over the list: the action that starts each part.
const SECTIONS: Dictionary[StringName, String] = {
	&"select": "Selection and groups",
	&"pause": "Time",
	&"pan_up": "Camera",
	&"formation_line": "Formations",
	&"stance_aggressive": "Stances and fire",
	&"attack_move": "Orders",
	&"restart_battle": "Game",
}
## Engine names of mouse buttons, shown in the player's language.
const MOUSE_NAMES: Array[String] = [
	"Left Mouse Button",
	"Right Mouse Button",
	"Middle Mouse Button",
	"Mouse Wheel Up",
	"Mouse Wheel Down",
	"Mouse Thumb Button 1",
	"Mouse Thumb Button 2",
]

var config: InputConfig

var _capturing: StringName = &""
var _modifier: Key = KEY_NONE
var _buttons: Dictionary[StringName, Button] = {}
var _status: Label


func _ready() -> void:
	title = "Key bindings"
	exclusive = true
	transient = true
	min_size = Vector2i(460, 320)
	close_requested.connect(_close)
	var surface := PanelContainer.new()
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.add_theme_stylebox_override(
		"panel", UiTheme.plate(UiTheme.SURFACE, Color.TRANSPARENT, 16.0, 0, 0)
	)
	add_child(surface)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	surface.add_child(content)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", UiTheme.GOLD)
	var note := UiTheme.plate(Color("221d17"), Color("5a4732"), 0.0, 6)
	note.content_margin_left = 12.0
	note.content_margin_right = 12.0
	note.content_margin_top = 7.0
	note.content_margin_bottom = 7.0
	_status.add_theme_stylebox_override("normal", note)
	content.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 2)
	scroll.add_child(rows)
	var stripe := 0
	for action: StringName in InputConfig.ACTIONS:
		if SECTIONS.has(action):
			var gap := Control.new()
			gap.custom_minimum_size.y = 0.0 if rows.get_child_count() == 0 else 8.0
			rows.add_child(gap)
			rows.add_child(UiTheme.heading(SECTIONS[action], 17))
			stripe = 0
		var row := PanelContainer.new()
		var fill := Color("1f242a") if stripe % 2 == 0 else Color("191d22")
		var plate := UiTheme.plate(fill, Color.TRANSPARENT, 0.0, 5, 0)
		plate.content_margin_left = 12.0
		plate.content_margin_right = 6.0
		plate.content_margin_top = 3.0
		plate.content_margin_bottom = 3.0
		row.add_theme_stylebox_override("panel", plate)
		rows.add_child(row)
		stripe += 1
		var line := HBoxContainer.new()
		row.add_child(line)
		var label := Label.new()
		label.text = InputConfig.ACTIONS[action]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(label)
		var button := Button.new()
		button.custom_minimum_size = Vector2(190.0, 32.0)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.add_theme_stylebox_override(
			"normal", UiTheme.key_plate(Color("2b2f36"), Color("57606b"))
		)
		button.add_theme_color_override("font_color", UiTheme.INK_BRIGHT)
		button.pressed.connect(_capture.bind(action))
		line.add_child(button)
		_buttons[action] = button
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	content.add_child(footer)
	var reset := Button.new()
	reset.text = "Restore Defaults"
	reset.custom_minimum_size.y = 40.0
	reset.pressed.connect(_restore)
	footer.add_child(reset)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var done := Button.new()
	done.text = "Done"
	done.custom_minimum_size = Vector2(130.0, 40.0)
	UiTheme.primary(done)
	done.pressed.connect(_close)
	footer.add_child(done)
	_refresh()


func open() -> void:
	_capturing = &""
	_refresh()
	popup_centered(Vector2i(660, 620))


func _input(event: InputEvent) -> void:
	if not visible or event.is_echo():
		return
	if event.is_action_pressed(&"ui_cancel"):
		set_input_as_handled()
		if _capturing == &"":
			_close()
		else:
			_capturing = &""
			_refresh()
		return
	if _capturing == &"":
		return
	if not event is InputEventKey and not event is InputEventMouseButton:
		return
	set_input_as_handled()
	if not _binding_pressed(event):
		return
	var problem := config.rebind(_capturing, event)
	if problem.is_empty():
		_capturing = &""
		_refresh()
	else:
		_status.text = "%s · %s" % [tr(problem), tr("press another key or Esc")]


func _binding_pressed(event: InputEvent) -> bool:
	var key := event as InputEventKey
	if key == null or not key.keycode in [KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META]:
		_modifier = KEY_NONE
		return event.is_pressed()
	if event.is_pressed():
		_modifier = key.keycode
		return false
	var released := _modifier == key.keycode
	_modifier = KEY_NONE
	return released


func _capture(action: StringName) -> void:
	_capturing = action
	_modifier = KEY_NONE
	_status.text = tr("Press a key for %s · Esc cancels") % tr(InputConfig.ACTIONS[action])
	if action in InputConfig.MOUSE_ACTIONS:
		_status.text += " · " + tr("mouse buttons accepted")
	_buttons[action].text = "…"


func _restore() -> void:
	var problem := config.reset()
	_capturing = &""
	_refresh()
	if not problem.is_empty():
		_status.text = problem


func _close() -> void:
	_capturing = &""
	hide()


func _refresh() -> void:
	_status.text = "Choose an action to change its binding"
	for action: StringName in _buttons:
		_buttons[action].text = readable(InputConfig.shortcut(action))


## [param shortcut] with the mouse button names translated.
static func readable(shortcut: String) -> String:
	for name in MOUSE_NAMES:
		shortcut = shortcut.replace(name, TranslationServer.translate(name))
	return shortcut
