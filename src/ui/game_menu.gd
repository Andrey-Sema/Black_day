class_name GameMenu
extends Control
## The title menu shown when the game starts and the pause menu on Esc in a battle. The menu
## only says what the player chose ([signal chosen]); the battle decides what that means.
## The battle stands still while the menu is open.

signal chosen(action: StringName)

enum Mode { MAIN, PAUSE }

## Seconds the quit button waits for the second press that confirms it in a battle.
const CONFIRM_SECONDS: float = 3.0
## [action, title, tooltip] of the title menu.
const MAIN_ITEMS: Array[Array] = [
	[&"continue", "Continue", "Return to the battle you saved or were fighting."],
	[&"story", "Story campaign", "The world map: routes between battles, profiles and upgrades."],
	[&"commander", "Commander's battle", "One siege with the difficulty and oaths you choose."],
	[&"endless", "Endless siege", "Wave after wave until the keep falls. Beat your record."],
	[&"assault", "Attack the keep", "Play the attacker: take the fortress by storm."],
	[&"options", "Options", "Language, interface size, sound, captions and colors."],
	[&"credits", "Credits", "The authors of the music and sounds, and their licenses."],
	[&"quit", "Quit", "Close the game. Campaign progress is saved every morning."],
]
const PAUSE_ITEMS: Array[Array] = [
	[&"resume", "Resume", "Back to the battle (Esc)."],
	[&"restart", "Restart battle", "Start this battle again from the beginning."],
	[&"save", "Save battle", 'Save this battle. "Continue" in the main menu returns to it.'],
	[&"options", "Options", "Language, interface size, sound, captions and colors."],
	[&"bindings", "Key bindings", "See and change the keyboard and mouse controls."],
	[&"story", "World map", "Leave the battle for the story campaign map."],
	[&"main", "Main menu", "Leave the battle for the title menu."],
	[&"quit", "Quit game", "Close the game. This battle's progress is lost."],
]

var mode: Mode = Mode.MAIN
## Tests that press every button switch this off so "Quit" does not end the test run.
var allow_quit: bool = true
var _title := Label.new()
var _subtitle := Label.new()
var _list := VBoxContainer.new()
var _buttons: Dictionary[StringName, Button] = {}
var _quit_armed_until: float = -1.0
var _can_continue: bool = true
var _time: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.03, 0.04, 0.06, 0.72)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("c8a45a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	panel.add_child(body)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 46)
	_title.add_theme_color_override("font_color", Color("f2c94c"))
	body.add_child(_title)
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_color_override("font_color", Color("9fb0bd"))
	body.add_child(_subtitle)
	_list.add_theme_constant_override("separation", 8)
	_list.custom_minimum_size.x = 340
	body.add_child(_list)
	open(mode)


func _process(delta: float) -> void:
	_time += delta
	if _quit_armed_until >= 0.0 and _time > _quit_armed_until:
		_quit_armed_until = -1.0
		_show_items()


## Shows the menu in [param new_mode]. [param can_continue]: the title menu offers "Continue"
## only when there is a battle to return to.
func open(new_mode: Mode, can_continue: bool = true) -> void:
	mode = new_mode
	visible = true
	_quit_armed_until = -1.0
	_can_continue = can_continue
	_show_items()


## Esc: closes the pause menu; the title menu stays.
func back() -> void:
	if mode == Mode.PAUSE:
		choose(&"resume")


func choose(action: StringName) -> void:
	if action == &"quit" and mode == Mode.PAUSE and _quit_armed_until < 0.0:
		_quit_armed_until = _time + CONFIRM_SECONDS
		_buttons[&"quit"].text = tr("Press again to quit")
		return
	if action == &"quit" and not allow_quit:
		return
	if action in [&"resume", &"continue", &"restart", &"commander", &"endless", &"assault"]:
		visible = false
	elif action == &"story":
		visible = false
	chosen.emit(action)


## A short report under the title ("Battle saved.").
func say(text: String) -> void:
	_subtitle.text = tr(text)


func has_item(action: StringName) -> bool:
	return _buttons.has(action) and _buttons[action].visible


func _show_items() -> void:
	_title.text = "BLACK DAY" if mode == Mode.MAIN else tr("Paused")
	_subtitle.text = (
		tr("Version %s") % str(ProjectSettings.get_setting("application/config/version", ""))
		if mode == Mode.MAIN
		else tr("The battle stands still while this menu is open.")
	)
	var items := MAIN_ITEMS if mode == Mode.MAIN else PAUSE_ITEMS
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_buttons.clear()
	for item in items:
		var action: StringName = item[0]
		var button := Button.new()
		button.text = str(item[1])
		button.tooltip_text = str(item[2])
		button.custom_minimum_size.y = 44
		button.add_theme_font_size_override("font_size", 21)
		button.pressed.connect(choose.bind(action))
		_list.add_child(button)
		_buttons[action] = button
	_buttons[&"quit"].visible = not OS.has_feature("web")
	if _buttons.has(&"continue"):
		_buttons[&"continue"].visible = _can_continue
