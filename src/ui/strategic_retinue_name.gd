class_name StrategicRetinueName
extends VBoxContainer
## Explicit rename, never autosaves on keystrokes; the facade validates the text.
signal requested(squad_id: int, name_text: String)

var field := LineEdit.new()
var save := Button.new()
var edit := Button.new()
var _row := HFlowContainer.new()
var _id: int


func _init() -> void:
	edit.text = "Rename squad"
	edit.custom_minimum_size.y = 44
	add_child(edit)
	add_child(_row)
	field.max_length = 100
	field.placeholder_text = "Squad name"
	field.custom_minimum_size = Vector2(136, 44)
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	_row.add_child(field)
	save.text = "Save squad name"
	save.custom_minimum_size.y = 44
	_row.add_child(save)
	_row.hide()
	edit.pressed.connect(_show_edit)
	save.pressed.connect(_submit)
	field.text_submitted.connect(func(_text: String) -> void: _submit())


## Keep the rename button next to the squad's other actions, not on a full-width row.
func place_edit_button(actions: Container) -> void:
	edit.reparent(actions)


func bind(id: int, label: String, locked: bool) -> void:
	_id = id
	field.text = label
	edit.disabled = locked


func _show_edit() -> void:
	_row.visible = not _row.visible
	if _row.visible:
		field.grab_focus()


func _submit() -> void:
	if not field.text.strip_edges().is_empty():
		requested.emit(_id, field.text)
