class_name SideMenu
extends PanelContainer
## The side menu (0.18.0, a player's report: many useful commands lived only on keys): the
## orders and windows a player needs most, each a button that shows its key. A click does what
## the key does (BattleHud.action_requested); the hero's ability goes through the selection
## panel. The arrow at the top folds the menu to a narrow strip.

signal action(action_name: StringName)
signal hero

## [action, label]; an empty action starts a new group.
const ENTRIES: Array[Array] = [
	[&"", "Squads"],
	[&"focus_selection", "Show selected"],
	[&"attack_move", "Attack move"],
	[&"retreat", "Retreat"],
	[&"sortie", "Sortie"],
	[&"stance_hold", "Hold ground"],
	[&"set_rally_point", "Rally point"],
	[&"", "Battle"],
	[&"pause", "Pause"],
	[&"speed_2", "Double speed"],
	[&"open_guide", "Field guide"],
	[&"open_bindings", "Key bindings"],
]
const WIDTH: float = 190.0

var _body := VBoxContainer.new()
var _fold := Button.new()
var _buttons: Dictionary[StringName, Button] = {}


func _init() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.125, 0.157, 0.88)
	style.border_color = Color("c8a45a")
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(6)
	add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	add_child(column)
	_fold.text = "▸"
	_fold.tooltip_text = "Fold or unfold the side menu."
	_fold.focus_mode = Control.FOCUS_NONE
	_fold.pressed.connect(func() -> void: set_folded(_body.visible))
	column.add_child(_fold)
	column.add_child(_body)
	var ability := _button("Hero ability", "The selected hero's ability.")
	ability.pressed.connect(hero.emit)
	for entry: Array in ENTRIES:
		var id: StringName = entry[0]
		if id == &"":
			var caption := Label.new()
			caption.text = str(entry[1])
			caption.add_theme_color_override("font_color", Color("c8a45a"))
			_body.add_child(caption)
			if str(entry[1]) == "Battle":
				_body.move_child(ability, caption.get_index())
			continue
		var button := _button(str(entry[1]), "")
		button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED  # translated with its key
		button.pressed.connect(action.emit.bind(id))
		_buttons[id] = button
	refresh_keys()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED:
		refresh_keys()


## Shows each button's key (after the player rebinds them, too).
func refresh_keys() -> void:
	for id: StringName in _buttons:
		var key := InputConfig.shortcut(id)
		_buttons[id].tooltip_text = (
			tr(InputConfig.ACTIONS[id]) + ("" if key.is_empty() else " [%s]" % key)
		)
		_buttons[id].set_meta("key", key)
		_buttons[id].text = _label(id, key)


func set_folded(folded: bool) -> void:
	_body.visible = not folded
	_fold.text = "◂" if folded else "▸"
	custom_minimum_size.x = 0.0 if folded else WIDTH
	reset_size()


func is_folded() -> bool:
	return not _body.visible


func _label(id: StringName, key: String) -> String:
	var title := ""
	for entry: Array in ENTRIES:
		if entry[0] == id:
			title = tr(str(entry[1]))
	return title if key.is_empty() else "%s  [%s]" % [title, key]


func _button(label: String, tip: String) -> Button:
	var button := Button.new()
	button.text = label
	button.tooltip_text = tip
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", 15)
	_body.add_child(button)
	return button
