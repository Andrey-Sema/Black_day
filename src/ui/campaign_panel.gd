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
var _gear := OptionButton.new()
var _banner := OptionButton.new()
var _units := OptionButton.new()
var _morning := HBoxContainer.new()
var _management := VBoxContainer.new()
var _advance: Button
var _load: Button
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
	_button(_morning, "Hire", "hire", _units).tooltip_text = "Hire the chosen squad for gold."
	var roster_row := _row(_management)
	roster_row.add_child(_roster)
	var dismiss := _button(roster_row, "Dismiss", "dismiss", _roster)
	dismiss.tooltip_text = "Send the chosen squad home (frees a squad slot)."
	var building_row := _row(_management)
	building_row.add_child(_buildings)
	var build := _button(building_row, "Build", "build", _buildings)
	build.tooltip_text = "Build the chosen building in the keep: more squads, income or supplies."
	var colors := _row(_management)
	colors.add_child(_banner)
	for palette in Heraldry.NAMES.size():
		_banner.add_item(tr(Heraldry.NAMES[palette]))
	_banner.item_selected.connect(func(index: int) -> void: requested.emit("banner", str(index)))
	var equipment := _row(_management)
	equipment.add_child(_gear)
	var equip := Button.new()
	equip.text = "Equip hero"
	equip.tooltip_text = "Buy the chosen gear for the hero chosen in the squad list above."
	equip.pressed.connect(
		func() -> void: requested.emit("gear", "%s %s" % [_selected(_roster), _selected(_gear)])
	)
	equipment.add_child(equip)
	var shop := _row(_management)
	var powder := _button(shop, "Buy powder", "stock", null, "powder")
	powder.tooltip_text = "Gunpowder for arquebusiers, musketeers and cannon towers."
	_button(shop, "Buy mana", "stock", null, "mana").tooltip_text = "Mana for battle mages."
	var actions := _row(body)
	_advance = _button(actions, "Start assault", "advance")
	_advance.tooltip_text = "Finish preparations and move on to the next part of the day."
	_ransom = _button(actions, "Ransom", "ransom")
	_ransom.tooltip_text = "Release the prisoners taken in battle for gold."
	_retry = _button(actions, "Retry day", "retry")
	_retry.tooltip_text = "Return to this day's morning preparations and try again."
	_load = _button(actions, "Load checkpoint", "load")
	_load.tooltip_text = "Load the last saved day."
	body.add_child(_notice)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.x = 390
	for picker: OptionButton in [_roster, _buildings, _units, _gear, _banner]:
		picker.focus_mode = Control.FOCUS_NONE


func bind(db: GameDB, state: CampaignState) -> void:
	_banner.select(state.heraldry)
	if _gear.item_count == 0:
		for item in range(1, HeroProgress.GEAR_NAMES.size()):
			var label := tr(HeroProgress.GEAR_NAMES[item])
			_item(_gear, "%s · %dg" % [label, HeroProgress.gear_cost(db, item)], str(item))
	var selected_unit := _selected(_units)
	_units.clear()
	var ids: Array = db.units.keys()
	ids.sort()
	for id: StringName in ids:
		var def := db.get_unit(id)
		if not def.is_hireable():
			continue
		_item(_units, "%s · %dg" % [UiText.unit(id), state.hire_price(def)], String(id))
	_select(_units, selected_unit)
	var selected_building := _selected(_buildings)
	_buildings.clear()
	for building: String in CampaignState.BUILDINGS:
		if not state.buildings.has(building):
			var cost := state.building_price(building)
			_item(_buildings, "%s · %dg" % [tr(building.capitalize()), cost], building)
	_select(_buildings, selected_building)
	var selected_squad := _selected(_roster)
	_roster.clear()
	for row: Dictionary in state.roster:
		var kind := UiText.unit(StringName(str(row["kind"])))
		if row.has("name"):
			var grade := HeroProgress.level(DataConvert.to_int(row.get("xp")))
			kind = "%s · %s · V%d" % [row["name"], kind, grade - 1]
		var fit := DataConvert.to_int(row["fit"])
		var wounded: Array = row["wounded"]
		var label := "%s · %d fit, %d wounded" % [kind, fit, wounded.size()]
		var def := db.get_unit(StringName(str(row["kind"])))
		if def.has_tag(&"hero"):
			var rank := HeroProgress.level(DataConvert.to_int(row.get("xp")))
			label += (
				" · L%d %s" % [rank, HeroProgress.GEAR_NAMES[DataConvert.to_int(row.get("gear"))]]
			)
		_item(_roster, label, str(DataConvert.to_int(row["id"])))
	_select(_roster, selected_squad)


func update_state(state: CampaignState, world: SimWorld, notice: String) -> void:
	var phase_name: String = PHASE.keys()[state.phase]
	_header.text = tr("Day %d/%d · %s") % [state.day, state.duration, tr(phase_name.capitalize())]
	var fighting := state.phase in [PHASE.ASSAULT, PHASE.RAID]
	var powder := world.supplies.powder if fighting else state.powder
	var mana := world.supplies.mana if fighting else state.mana
	_stocks.text = (
		tr("%d gold  ·  %d powder  ·  %d mana  ·  %d/%d squads")
		% [state.gold, powder, mana, state.roster.size(), state.squad_cap()]
	)
	_preview.visible = state.phase in [PHASE.MORNING, PHASE.ASSAULT, PHASE.RAID]
	if world.commander != null:
		_preview.text = UiText.wave(world.commander)
		if world.front != null:
			_preview.text += "\n" + UiText.front_label(world.front)
	_notice.text = tr(notice if not notice.is_empty() else state.summary)
	_management.visible = state.can_manage()
	_load.visible = state.story_id.is_empty()
	_morning.visible = state.phase == PHASE.MORNING
	_advance.visible = state.can_manage()
	_ransom.visible = state.phase == PHASE.NIGHT and state.prisoners > 0
	_ransom.text = tr("Ransom %d") % state.prisoners
	_retry.visible = state.phase == PHASE.DEFEAT
	if state.phase == PHASE.MORNING:
		_advance.text = "Start assault"
	elif state.phase == PHASE.NIGHT:
		if CampaignBattle.raid_due(state):
			_advance.text = "Defend against raid"
		else:
			_advance.text = "Finish day" if state.day == state.duration else "Next morning"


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
