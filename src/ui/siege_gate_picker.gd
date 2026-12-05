class_name SiegeGatePicker
extends HFlowContainer
## Four gate selectors stay separate from the frontage used for mounting and tower sites.

signal chosen(index: int)

var _buttons: Dictionary[int, Button] = {}


func bind_wall(wall: SiegeFortress) -> void:
	_buttons.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	visible = wall.ring != null
	if wall.ring == null:
		return
	var pieces: Array[SiegeSegment] = wall.segments.duplicate()
	pieces.append_array(wall.ring.pieces)
	for piece: SiegeSegment in pieces:
		if not piece.gate:
			continue
		var button := Button.new()
		button.text = tr("Gate %d") % (piece.index + 1)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		UiTiles.paint(button, &"gate")
		button.pressed.connect(chosen.emit.bind(piece.index))
		add_child(button)
		_buttons[piece.index] = button


func has_gate(index: int) -> bool:
	return _buttons.has(index)


func mark(wall: SiegeFortress, active: int) -> void:
	for index in _buttons:
		var button := _buttons[index]
		button.set_pressed_no_signal(index == active)
		var gate := wall.segment(index)
		button.tooltip_text = tr("Wall %d/%d HP") % [gate.hp, gate.max_hp]
