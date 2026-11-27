class_name CampaignPanel
extends PanelContainer
## Campaign day at the top left (day, stocks, the coming wave, notices and the day's next
## step), and two pages of the bottom command bar: the army (hire, dismiss, equip heroes)
## and the keep (buildings, supplies, banner). Every choice is its own button with a price.

signal requested(action: String, argument: String)

const PHASE := CampaignState.Phase
## Summary colour per CampaignBattle.Rating: Normal, Good, Excellent.
const RATING_COLORS: Array[Color] = [Color("d8dde2"), Color("9fd36b"), Color("f0c95a")]

## Command bar pages, filled in _ready() and mounted by BattleHud.
var army_page := VBoxContainer.new()
var keep_page := VBoxContainer.new()
var _header := Label.new()
var _stocks := Label.new()
var _preview := Label.new()
var _notice := Label.new()
var _hire_row := HFlowContainer.new()
var _building_row := HFlowContainer.new()
var _hire_buttons: Array[Button] = []
var _manage_buttons: Array[Button] = []
var _roster := OptionButton.new()
var _gear := OptionButton.new()
var _banner := OptionButton.new()
var _advance: Button
var _load: Button
var _ransom: Button
var _retry: Button
var _repeat: Button


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.125, 0.157, 0.88)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	_header.add_theme_font_size_override("font_size", 20)
	body.add_child(_header)
	body.add_child(_stocks)
	body.add_child(_preview)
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
	_build_army()
	_build_keep()


func _build_army() -> void:
	var roster_row := _row(army_page)
	_caption(roster_row, "Your squads:")
	roster_row.add_child(_roster)
	var dismiss := _button(roster_row, "Dismiss", "dismiss", _roster)
	dismiss.tooltip_text = "Send the chosen squad home (frees a squad slot)."
	_manage_buttons.append(dismiss)
	_caption(roster_row, "Hero gear:")
	roster_row.add_child(_gear)
	var equip := Button.new()
	equip.text = "Equip hero"
	equip.tooltip_text = "Buy the chosen gear for the hero chosen in your squads."
	equip.focus_mode = Control.FOCUS_NONE
	equip.pressed.connect(
		func() -> void: requested.emit("gear", "%s %s" % [_selected(_roster), _selected(_gear)])
	)
	roster_row.add_child(equip)
	_manage_buttons.append(equip)
	var paths := _row(army_page)
	_caption(paths, "Veteran hero's path:")
	for entry: Array in [
		["steady", "Steady", "The hero's own squad never wavers."],
		["inspiring", "Inspiring", "Squads near the hero stand firmer."],
	]:
		var path := str(entry[0])
		var button := Button.new()
		button.text = str(entry[1])
		button.tooltip_text = str(entry[2])
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(
			func() -> void: requested.emit("mastery", "%s %s" % [_selected(_roster), path])
		)
		paths.add_child(button)
		_manage_buttons.append(button)
	var again := _button(army_page, "Hire like yesterday", "repeat_hires")
	again.tooltip_text = "Hire the same squads as on the previous morning, as gold allows."
	_repeat = again
	_caption(army_page, "Hire a squad (cheapest first):")
	army_page.add_child(_hire_row)
	for picker: OptionButton in [_roster, _gear, _banner]:
		picker.focus_mode = Control.FOCUS_NONE


func _build_keep() -> void:
	_caption(keep_page, "Build in the keep:")
	keep_page.add_child(_building_row)
	var shop := _row(keep_page)
	_caption(shop, "Supplies:")
	var powder := _button(shop, "Buy powder", "stock", null, "powder")
	powder.tooltip_text = "Gunpowder for arquebusiers, musketeers and cannon towers."
	var mana := _button(shop, "Buy mana", "stock", null, "mana")
	mana.tooltip_text = "Mana for battle mages."
	var repair := _button(shop, "Repair all walls", "repair_all")
	repair.tooltip_text = "Repair every damaged wall section and tower, as gold allows."
	_manage_buttons.append_array([powder, mana, repair])
	_caption(shop, "Banner:")
	shop.add_child(_banner)
	for palette in Heraldry.NAMES.size():
		_banner.add_item(tr(Heraldry.NAMES[palette]))
	_banner.tooltip_text = "The colours of your army."
	_banner.item_selected.connect(func(index: int) -> void: requested.emit("banner", str(index)))


## Pages never mounted in a command bar (tests, a panel without a HUD) go with the panel.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for page: Variant in [army_page, keep_page]:
			if is_instance_valid(page) and (page as Node).get_parent() == null:
				(page as Node).free()


func bind(db: GameDB, state: CampaignState) -> void:
	_banner.select(state.heraldry)
	if _gear.item_count == 0:
		for item in range(1, HeroProgress.GEAR_NAMES.size()):
			var label := tr(HeroProgress.GEAR_NAMES[item])
			_item(_gear, "%s · %dg" % [label, HeroProgress.gear_cost(db, item)], str(item))
	_clear(_hire_row)
	_hire_buttons.clear()
	var hireable: Array[UnitDef] = []
	for id: StringName in db.units:
		if db.get_unit(id).is_hireable():
			hireable.append(db.get_unit(id))
	hireable.sort_custom(
		func(a: UnitDef, b: UnitDef) -> bool:
			var price_a := state.hire_price(a)
			var price_b := state.hire_price(b)
			return price_a < price_b or (price_a == price_b and String(a.id) < String(b.id))
	)
	for def in hireable:
		var id := def.id
		var label := "%s · %dg" % [UiText.unit(id), state.hire_price(def)]
		var hire := _button(_hire_row, label, "hire", null, String(id))
		hire.set_meta("hint", UiText.unit_summary(def))
		_hire_buttons.append(hire)
	_clear(_building_row)
	for building: String in CampaignState.BUILDINGS:
		if not state.can_build(building):
			continue
		var title := tr(building.capitalize())
		var limit := state.building_limit(building)
		if limit > 1:
			title += " %d/%d" % [state.building_count(building) + 1, limit]
		var label := "%s · %dg" % [title, state.building_price(building)]
		var build := _button(_building_row, label, "build", null, building)
		build.set_meta("hint", UiHints.BUILDINGS.get(building, ""))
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
	for entry: Array in UiHints.TRIALS:
		if (state.trials & DataConvert.to_int(entry[0])) != 0:
			_header.text += " · " + tr(str(entry[1]))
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
	_notice.text = UiText.t(notice if not notice.is_empty() else state.summary)
	var rated := notice.is_empty() and state.phase == PHASE.NIGHT and state.last_rating >= 0
	var tint: Color = RATING_COLORS[state.last_rating] if rated else Color.WHITE
	_notice.add_theme_color_override("font_color", tint)
	var manage := state.can_manage()
	var morning := state.phase == PHASE.MORNING
	for button in _hire_buttons:
		_allow(button, morning, UiHints.HIRE_MORNING)
	for child in _building_row.get_children():
		_allow(child as Button, manage, UiHints.MANAGE_ONLY)
	for button in _manage_buttons:
		_allow(button, manage, UiHints.MANAGE_ONLY)
	_banner.disabled = not manage
	var ironman := state.has_trial(CampaignState.Trial.IRONMAN)
	_load.visible = state.story_id.is_empty() and not ironman
	_allow(_repeat, morning and not state.hires_yesterday.is_empty(), UiHints.NOTHING_YESTERDAY)
	_repeat.text = tr("Hire like yesterday (%d)") % state.hires_yesterday.size()
	_advance.visible = state.can_manage()
	_ransom.visible = state.phase == PHASE.NIGHT and state.prisoners > 0
	_ransom.text = tr("Ransom %d") % state.prisoners
	_retry.visible = state.phase == PHASE.DEFEAT and not ironman
	if state.phase == PHASE.MORNING:
		_advance.text = "Start assault"
	elif state.phase == PHASE.NIGHT:
		if CampaignBattle.raid_due(state):
			_advance.text = "Defend against raid"
		else:
			_advance.text = "Finish day" if state.day == state.duration else "Next morning"


func _allow(button: Button, allowed: bool, reason: String) -> void:
	button.disabled = not allowed
	if not button.has_meta("hint"):
		button.set_meta("hint", button.tooltip_text)
	var hint: String = button.get_meta("hint")
	button.tooltip_text = UiHints.compose(hint, "" if allowed else reason)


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


static func _caption(parent: Control, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color("9fb0bd"))
	parent.add_child(label)


static func _clear(row: Control) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()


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
