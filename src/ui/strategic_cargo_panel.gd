class_name StrategicCargoPanel
extends PanelContainer
## Mandatory, explicit final-morning cargo choice. The panel only emits requested amounts.
## StoryFlow validates and commits them on a ready frame; zero is an explicit valid choice.

signal requested(gold: int, powder: int)
signal dismissed

var _gold := SpinBox.new()
var _powder := SpinBox.new()
var _status := Label.new()
var _confirm := Button.new()
var _back := Button.new()


func _init() -> void:
	hide()
	add_theme_stylebox_override("panel", UiTheme.panel_style(22.0, 0.98, true, 2))
	custom_minimum_size.x = 450
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	var title := Label.new()
	title.text = "Prepare the evacuation convoy"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color("e9c47c"))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var detail := Label.new()
	detail.text = (
		"Gold and powder are loaded into two separate resident companies. "
		+ "They must reach the western exit alive. Cargo left behind is lost."
	)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(detail)
	for entry: Array in [["Gold to carry", _gold], ["Powder to carry", _powder]]:
		var row := HBoxContainer.new()
		box.add_child(row)
		var label := Label.new()
		label.text = str(entry[0])
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(label)
		var input := entry[1] as SpinBox
		input.min_value = 0
		input.step = 1
		input.rounded = true
		input.allow_greater = false
		input.allow_lesser = false
		input.custom_minimum_size = Vector2(155, 48)
		input.accessibility_name = tr(label.text)
		row.add_child(input)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", Color("e9c47c"))
	box.add_child(_status)
	var actions := HFlowContainer.new()
	box.add_child(actions)
	_confirm.text = "Load cargo"
	_confirm.custom_minimum_size.y = 50
	_confirm.pressed.connect(_request)
	actions.add_child(_confirm)
	_back.text = "Back to preparations"
	_back.custom_minimum_size.y = 50
	_back.pressed.connect(
		func() -> void:
			hide()
			dismissed.emit()
	)
	actions.add_child(_back)


func offer(state: CampaignState) -> void:
	_gold.max_value = state.gold
	_powder.max_value = state.powder
	_gold.value = 0
	_powder.value = 0
	_confirm.disabled = false
	_back.disabled = false
	_status.text = (
		tr("Available: %d gold / %d powder. Zero is allowed.") % [state.gold, state.powder]
	)
	show()
	_gold.get_line_edit().grab_focus()


func refused() -> void:
	_confirm.disabled = false
	_back.disabled = false
	_status.text = tr("The evacuation cargo cannot be loaded.")


func _request() -> void:
	_confirm.disabled = true
	_back.disabled = true
	requested.emit(roundi(_gold.value), roundi(_powder.value))
