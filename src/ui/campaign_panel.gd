class_name CampaignPanel
extends PanelContainer

signal requested(action: String, argument: String)

const PHASE := CampaignState.Phase

var _header := Label.new()
var _stocks := Label.new()
var _preview := Label.new()
var _notice := Label.new()
var _roster := OptionButton.new()
var _buildings := OptionButton.new()
var _units := OptionButton.new()
var _morning := HBoxContainer.new()
var _management := VBoxContainer.new()
var _advance: Button
var _ransom: Button
var _retry: Button


func _ready() -> void:
	var body := VBoxContainer.new()
	add_child(body)
	_header.add_theme_font_size_override("font_size", 20)
	body.add_child(_header)
	body.add_child(_stocks)
	body.add_child(_preview)
	body.add_child(_management)
	_management.add_child(_morning)
	_morning.add_child(_units)
	_button(_morning, "Hire", "hire", _units)
	var roster_row := _row(_management)
	roster_row.add_child(_roster)
	_button(roster_row, "Dismiss", "dismiss", _roster)
	var building_row := _row(_management)
	building_row.add_child(_buildings)
	_button(building_row, "Build", "build", _buildings)
	var shop := _row(_management)
	_button(shop, "Buy powder", "stock", null, "powder")
	_button(shop, "Buy mana", "stock", null, "mana")
	var actions := _row(body)
	_advance = _button(actions, "Start assault", "advance")
	_ransom = _button(actions, "Ransom", "ransom")
	_retry = _button(actions, "Retry day", "retry")
	_button(actions, "Load checkpoint", "load")
	body.add_child(_notice)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.x = 390
	for picker: OptionButton in [_roster, _buildings, _units]:
		picker.focus_mode = Control.FOCUS_NONE


func bind(db: GameDB, state: CampaignState) -> void:
	var selected_unit := _selected(_units)
	_units.clear()
	var ids: Array = db.units.keys()
	ids.sort()
	for id: StringName in ids:
		var def := db.get_unit(id)
		var price := def.cost_gold
		if def.has_tag(&"mage") and not state.buildings.has("guild"):
			price += 70
		_item(_units, "%s · %dg" % [String(id).capitalize(), price], String(id))
	_select(_units, selected_unit)
	var selected_building := _selected(_buildings)
	_buildings.clear()
	for building: String in CampaignState.BUILDINGS:
		if not state.buildings.has(building):
			var cost: int = CampaignState.BUILDINGS[building]
			_item(_buildings, "%s · %dg" % [building.capitalize(), cost], building)
	_select(_buildings, selected_building)
	var selected_squad := _selected(_roster)
	_roster.clear()
	for row: Dictionary in state.roster:
		var kind := str(row["kind"]).capitalize()
		var fit := DataConvert.to_int(row["fit"])
		var wounded: Array = row["wounded"]
		var label := "%s · %d fit, %d wounded" % [kind, fit, wounded.size()]
		_item(_roster, label, str(DataConvert.to_int(row["id"])))
	_select(_roster, selected_squad)


func update_state(state: CampaignState, world: SimWorld, notice: String) -> void:
	var phase_name: String = PHASE.keys()[state.phase]
	_header.text = "Day %d/%d · %s" % [state.day, CampaignState.DAYS, phase_name.capitalize()]
	var fighting := state.phase in [PHASE.ASSAULT, PHASE.RAID]
	var powder := world.supplies.powder if fighting else state.powder
	var mana := world.supplies.mana if fighting else state.mana
	_stocks.text = (
		"%d gold  ·  %d powder  ·  %d mana  ·  %d/%d squads"
		% [state.gold, powder, mana, state.roster.size(), state.squad_cap()]
	)
	_preview.visible = state.phase in [PHASE.MORNING, PHASE.ASSAULT, PHASE.RAID]
	if world.commander != null:
		_preview.text = world.commander.preview()
	_notice.text = notice if not notice.is_empty() else state.summary
	_management.visible = state.can_manage()
	_morning.visible = state.phase == PHASE.MORNING
	_advance.visible = state.can_manage()
	_ransom.visible = state.phase == PHASE.NIGHT and state.prisoners > 0
	_ransom.text = "Ransom %d" % state.prisoners
	_retry.visible = state.phase == PHASE.DEFEAT
	if state.phase == PHASE.MORNING:
		_advance.text = "Start assault"
	elif state.phase == PHASE.NIGHT:
		if CampaignBattle.raid_due(state):
			_advance.text = "Defend against raid"
		else:
			_advance.text = "Finish day" if state.day == CampaignState.DAYS else "Next morning"


func _button(
	parent: Control,
	label: String,
	action: String,
	picker: OptionButton = null,
	fallback: String = ""
) -> Button:
	var button := Button.new()
	button.text = label
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(
		func() -> void: requested.emit(action, fallback if picker == null else _selected(picker))
	)
	parent.add_child(button)
	return button


static func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	return row


static func _item(picker: OptionButton, label: String, value: String) -> void:
	picker.add_item(label)
	picker.set_item_metadata(picker.item_count - 1, value)


static func _selected(picker: OptionButton) -> String:
	return str(picker.get_selected_metadata()) if picker.selected >= 0 else ""


static func _select(picker: OptionButton, value: String) -> void:
	for index in picker.item_count:
		if str(picker.get_item_metadata(index)) == value:
			picker.select(index)
			return
