class_name InputBindingsWindow
extends Window
## A modal settings list. Captured keys stay in this window.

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
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 16)
	add_child(margin)
	var content := VBoxContainer.new()
	margin.add_child(content)
	_status = Label.new()
	content.add_child(_status)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)
	var rows := GridContainer.new()
	rows.columns = 2
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	for action: StringName in InputConfig.ACTIONS:
		var label := Label.new()
		label.text = InputConfig.ACTIONS[action]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rows.add_child(label)
		var button := Button.new()
		button.pressed.connect(_capture.bind(action))
		rows.add_child(button)
		_buttons[action] = button
	var footer := HBoxContainer.new()
	content.add_child(footer)
	var reset := Button.new()
	reset.text = "Restore Defaults"
	reset.pressed.connect(_restore)
	footer.add_child(reset)
	var done := Button.new()
	done.text = "Done"
	done.pressed.connect(_close)
	footer.add_child(done)
	_refresh()


func open() -> void:
	_capturing = &""
	_refresh()
	popup_centered(Vector2i(620, 560))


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
		_status.text = problem + " · press another key or Esc"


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
	_status.text = "Press a key for " + InputConfig.ACTIONS[action] + " · Esc cancels"
	if action in InputConfig.MOUSE_ACTIONS:
		_status.text += " · mouse buttons accepted"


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
		_buttons[action].text = InputConfig.shortcut(action)
