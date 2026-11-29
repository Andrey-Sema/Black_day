class_name FieldModeToggles
extends RefCounted
## The "Place on the field" toggles of the siege panel (towers and traps pages share one
## state): while on, towers and traps go where the player clicks on the field, not on the
## chosen wall section.

var on: bool = false
var _toggles: Array[Button] = []


## A new toggle bound to the shared state.
func make() -> Button:
	var toggle := Button.new()
	toggle.text = "Place on the field"
	toggle.toggle_mode = true
	toggle.focus_mode = Control.FOCUS_NONE
	toggle.tooltip_text = UiHints.FIELD_MODE
	toggle.toggled.connect(_set_on)
	_toggles.append(toggle)
	return toggle


func _set_on(value: bool) -> void:
	on = value
	for toggle in _toggles:
		toggle.set_pressed_no_signal(value)
