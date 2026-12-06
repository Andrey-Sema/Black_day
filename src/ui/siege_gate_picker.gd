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
		button.text = label(wall, piece)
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
		button.tooltip_text = describe(wall, gate)


## The lane id is a simulation key, not a useful name when four gates share a map.
static func label(wall: SiegeFortress, gate: SiegeSegment) -> String:
	if not wall.west_field:
		return str(TranslationServer.translate(&"Gate %d")) % (gate.index + 1)
	var north := gate.center() < wall.bounds.get_center().y
	var west := wall.west_section(gate.index)
	var title := &"East · north" if north else &"East · south"
	if west:
		title = &"West · north" if north else &"West · south"
	return str(TranslationServer.translate(title))


func describe(
	wall: SiegeFortress, gate: SiegeSegment, quote: PackedStringArray = PackedStringArray()
) -> String:
	var state: String = SiegeSegment.GateState.keys()[gate.gate_state()]
	var name_text := label(wall, gate)
	var status := "%s · %s · %d/%d HP" % [name_text, tr(state.capitalize()), gate.hp, gate.max_hp]
	if not quote.is_empty():
		status += quote[1] + ("\n" + tr(quote[0]) if not quote[0].is_empty() else "")
	return status


func update_info(
	label_widget: Label,
	wall: SiegeFortress,
	gate: SiegeSegment,
	quote: PackedStringArray,
	manage: bool
) -> void:
	label_widget.text = describe(wall, gate, quote if manage else PackedStringArray())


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


static func repair_quote(
	world: SimWorld,
	gate: SiegeSegment,
	squads: Array[SimSquad],
	management: bool,
	preparation: CampaignState,
	economy: RulesCatalog.Economy,
	gold: int
) -> PackedStringArray:
	var siege := world.siege
	var reason := repair_reason(siege, gate, squads, management)
	var price := CampaignFort.repair_price(economy, gate) if management and economy != null else -1
	if management and preparation != null:
		return preparation_quote(siege, gate, preparation)
	if reason.is_empty() and CampaignSmithy.siege_gate_blocked(world, siege):
		reason = CampaignSmithy.GATE_LOCK
	if reason.is_empty() and gold >= 0 and price > gold:
		reason = TranslationServer.translate(&"Not enough gold.")
	var cost := "\n" + TranslationServer.translate(&"%d gold") % price if price >= 0 else ""
	return PackedStringArray([reason, cost])


static func preparation_quote(
	siege: SiegeBattle, gate: SiegeSegment, state: CampaignState
) -> PackedStringArray:
	if not siege.needs_repair(gate) and not CampaignTowerRepair.mechanism_only(state, siege, gate):
		return PackedStringArray([UiHints.NO_DAMAGE, ""])
	var reason := CampaignSmithy.gate_refusal(state)
	if not reason.is_empty():
		if not state.buildings.has("smithy"):
			reason = "Build a smithy before repairing the gate."
		elif not state.working("market"):
			reason = "A working market is required."
		elif state.smithy_crew == 0:
			reason = "Assign a townsman to the smithy."
	var price := CampaignTowerRepair.section_price(state, siege, gate)
	if reason.is_empty() and state.gold < price:
		reason = "Not enough gold."
	var cost := "\n" + TranslationServer.translate(&"%d gold") % price
	return PackedStringArray([reason, cost])
