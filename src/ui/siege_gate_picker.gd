class_name SiegeGatePicker
extends HFlowContainer
## Each actual gate gets one selector, including gates on the rear of a castle ring.

signal chosen(index: int)

var _buttons: Dictionary[int, Button] = {}


func bind_wall(wall: SiegeFortress) -> void:
	_buttons.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var pieces: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.ring != null:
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
		button.tooltip_text = describe(gate)


func describe(gate: SiegeSegment) -> String:
	var state: String = SiegeSegment.GateState.keys()[gate.gate_state()]
	var name_text := tr("Gate %d") % (gate.index + 1)
	return "%s · %s · %d/%d HP" % [name_text, tr(state.capitalize()), gate.hp, gate.max_hp]


static func repair_reason(
	siege: SiegeBattle, gate: SiegeSegment, squads: Array[SimSquad], management: bool
) -> String:
	if not siege.needs_repair(gate):
		return UiHints.NO_DAMAGE
	if management:
		return ""
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return UiHints.NOT_NOW
	if not squads.any(func(squad: SimSquad) -> bool: return squad.def.has_tag(&"sapper")):
		return UiHints.NEEDS_SAPPERS
	return ""
