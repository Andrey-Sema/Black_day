class_name SiegeGatePicker
extends GridContainer
## Each actual gate gets one selector, including gates on the rear of a castle ring.

signal chosen(index: int)

const MARK_COLOR := Color("ffe19a")

var _buttons: Dictionary[int, Button] = {}
var _marker_rects: Dictionary[int, Rect2] = {}
var _marked: int = -1


func bind_wall(wall: SiegeFortress) -> void:
	_buttons.clear()
	_marker_rects.clear()
	_marked = -1
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var pieces: Array[SiegeSegment] = wall.segments.duplicate()
	if wall.ring != null:
		pieces.append_array(wall.ring.pieces)
	var gates := pieces.filter(func(piece: SiegeSegment) -> bool: return piece.gate)
	columns = 2 if wall.west_field else maxi(1, gates.size())
	if wall.west_field:
		gates.sort_custom(
			func(a: SiegeSegment, b: SiegeSegment) -> bool:
				return map_slot(wall, a) < map_slot(wall, b)
		)
	for piece: SiegeSegment in gates:
		var button := Button.new()
		button.text = label(wall, piece)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		UiTiles.paint(button, &"gate")
		var selected := button.get_theme_stylebox(&"pressed").duplicate() as StyleBoxFlat
		selected.border_color = MARK_COLOR
		selected.bg_color = Color("544121")
		button.add_theme_stylebox_override(&"pressed", selected)
		button.add_theme_stylebox_override(&"hover_pressed", selected)
		button.pressed.connect(chosen.emit.bind(piece.index))
		add_child(button)
		_buttons[piece.index] = button
		_marker_rects[piece.index] = marker_rect(wall, piece)


func has_gate(index: int) -> bool:
	return _buttons.has(index)


func mark(wall: SiegeFortress, active: int) -> void:
	_marked = active
	for index in _buttons:
		var button := _buttons[index]
		button.set_pressed_no_signal(index == active)
		var gate := wall.segment(index)
		button.tooltip_text = describe(wall, gate)


## Row-major like the battlefield: top-left, top-right, bottom-left, bottom-right; then the
## gates of the north and the south wall.
static func map_slot(wall: SiegeFortress, gate: SiegeSegment) -> int:
	if gate in wall.side_gates:
		return 4 if wall.ring.run_of(gate) == SiegeRing.TOP else 5
	var center := wall.courtyard_bounds().get_center()
	var pos := wall.center(gate)
	return (0 if pos.y < center.y else 2) + (0 if pos.x < center.x else 1)


static func label(wall: SiegeFortress, gate: SiegeSegment) -> String:
	if not wall.west_field:
		return UiText.place(wall, gate.index)
	var labels: Array[StringName] = [&"Upper left", &"Upper right", &"Lower left", &"Lower right"]
	labels.append_array([&"North wall", &"South wall"])
	return str(TranslationServer.translate(labels[map_slot(wall, gate)]))


static func marker_rect(wall: SiegeFortress, gate: SiegeSegment) -> Rect2:
	var start := wall.position_on(gate, gate.band.x, -wall.half_width)
	var bounds := Rect2(BattleSpace.project(start, wall.height), Vector2.ZERO)
	for along: float in [gate.band.x, gate.band.y]:
		for offset: float in [-wall.half_width, wall.half_width]:
			var corner := wall.position_on(gate, along, offset)
			bounds = bounds.expand(BattleSpace.project(corner, wall.height))
			bounds = bounds.expand(BattleSpace.project(corner))
	return bounds.grow(6.0)


func active_marker() -> Rect2:
	return _marker_rects.get(_marked, Rect2()) if is_visible_in_tree() else Rect2()


func paint_marker(canvas: Node2D) -> void:
	var bounds := active_marker()
	if not bounds.has_area():
		return
	canvas.draw_rect(bounds, Color(MARK_COLOR, 0.12))
	canvas.draw_rect(bounds, Color("292115"), false, 5.0, true)
	canvas.draw_rect(bounds, MARK_COLOR, false, 2.5, true)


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


## Evaluate the gate named by this control, not a different gate selected in another panel.
static func mechanism_reason(siege: SiegeBattle, gate: SiegeSegment) -> String:
	if siege.phase != SiegeBattle.Phase.ASSAULT:
		return UiHints.NOT_NOW
	if gate.hp <= 0 or gate.captured:
		return UiHints.SECTION_TAKEN
	if (
		siege.incidents != null
		and siege.incidents.gate_broken
		and gate.index == siege.fortress.gate_index
	):
		return UiHints.GATE_BROKEN
	return ""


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
