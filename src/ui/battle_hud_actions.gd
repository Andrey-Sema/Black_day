class_name BattleHudActions
extends HBoxContainer
## One action path for the full toolbar and the compact in-siege menu.

signal requested(action: StringName)

const SECONDARY: Array[Array] = [
	[&"open_story", "World map", "Story campaign: profiles, routes between battles and upgrades."],
	[&"open_options", "Options", "Language, interface size, sound, captions and colors."],
	[&"bug_report", "Report bug", "Save a bug report with a replay of this battle (also F9)."],
	[&"open_guide", "Guide", "Troops, counters and how the game works (F1)."],
	[&"open_bindings", "Key bindings", "See and change the keyboard and mouse controls."],
	[&"open_trial", "Test mode", "Chapters, gold and powers of the test mode (F10)."],
]

var pause_button := Button.new()
var speed_buttons: Array[Button] = []
var more := MenuButton.new()
var _extra_buttons: Array[Button] = []
var _mobile: bool = false
## The author's test mode is on: its button is offered.
var trial: bool = false:
	set(value):
		trial = value
		set_compact(more.visible)


func setup(mobile: bool) -> void:
	_mobile = mobile
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_button.text = "Pause"
	pause_button.toggle_mode = true
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.tooltip_text = (
		(
			tr("Tactical pause (%s): the battle stands still, but you can select squads and give")
			% InputConfig.shortcut(&"pause")
		)
		+ " "
		+ tr("orders. They start the moment you resume.")
	)
	pause_button.pressed.connect(requested.emit.bind(&"pause"))
	add_child(pause_button)
	pause_button.visible = not mobile
	for speed in 2:
		var button := _button(
			"×%d" % (speed + 1),
			tr("Battle speed ×%d.") % (speed + 1),
			StringName("speed_%d" % (speed + 1))
		)
		button.toggle_mode = true
		speed_buttons.append(button)
	_button("Menu", "Pause and open the menu (Esc).", &"open_menu").visible = not mobile
	for item: Array in SECONDARY:
		var id: StringName = item[0]
		_extra_buttons.append(_button(str(item[1]), str(item[2]), id))
	more.text = "More controls"
	more.tooltip_text = "Show map, settings and help."
	more.custom_minimum_size.y = 80.0 if mobile else 34.0
	more.focus_mode = Control.FOCUS_NONE
	add_child(more)
	more.about_to_popup.connect(_build_popup)
	more.get_popup().id_pressed.connect(_choose)
	set_compact(false)


func set_compact(compact: bool) -> void:
	more.visible = compact
	if not compact:
		more.get_popup().hide()
	for i in SECONDARY.size():
		_extra_buttons[i].visible = not compact and _available(i)


func _available(index: int) -> bool:
	if SECONDARY[index][0] == &"open_trial":
		return trial
	return not _mobile or SECONDARY[index][0] != &"open_bindings"


func _build_popup() -> void:
	var popup := more.get_popup()
	popup.clear()
	for i in SECONDARY.size():
		if _available(i):
			popup.add_item(tr(str(SECONDARY[i][1])), i)
			popup.set_item_tooltip(popup.item_count - 1, tr(str(SECONDARY[i][2])))


func _choose(index: int) -> void:
	if index >= 0 and index < SECONDARY.size() and _available(index):
		var id: StringName = SECONDARY[index][0]
		requested.emit(id)


func _button(title: String, tip: String, id: StringName) -> Button:
	var button := Button.new()
	button.text = title
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(requested.emit.bind(id))
	add_child(button)
	return button
