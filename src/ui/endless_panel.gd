class_name EndlessPanel
extends PanelContainer
## The endless siege's truce: the war chest, the time left and what it buys (EndlessCommand):
## wall repairs, new squads, dismissing the selected squads, or calling the next round early.
## Shown only during a truce; the sandbox turns its requests into commands.

signal requested(operation: EndlessCommand.Action, kind: StringName)

const ACTION := EndlessCommand.Action

var _title := Label.new()
var _info := Label.new()
var _repair := Button.new()
var _powder := Button.new()
var _dismiss := Button.new()
var _next := Button.new()
var _hires := GridContainer.new()
var _hire_buttons: Dictionary[StringName, Button] = {}
var _costs: Dictionary[StringName, int] = {}
var _catalog: GameDB


func _init() -> void:
	visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color("222721ed")
	style.border_color = Color("c8a45a")
	style.border_width_top = 2
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	add_child(body)
	_title.text = "Truce"
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", Color("f0c789"))
	body.add_child(_title)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_info)
	var row := HBoxContainer.new()
	body.add_child(row)
	for entry: Array in [
		[_repair, "Repair walls", ACTION.REPAIR, "Mend every damaged section and tower."],
		[_powder, "Buy powder", ACTION.BUY_POWDER, "Buy a shipment of gunpowder."],
		[_dismiss, "Dismiss selected", ACTION.DISMISS, "Send the selected squads away."],
		[_next, "Next round now", ACTION.NEXT_WAVE, "End the truce and call the next round."],
	]:
		var button: Button = entry[0]
		button.text = str(entry[1])
		button.tooltip_text = str(entry[3])
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(requested.emit.bind(entry[2] as EndlessCommand.Action, &""))
		row.add_child(button)
	var hire_title := Label.new()
	hire_title.text = "Hire squads"
	body.add_child(hire_title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(440, 210)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(scroll)
	_hires.columns = 2
	_hires.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_hires)


## Builds one hire button per hireable unit of [param db], cheapest first.
func bind(db: GameDB) -> void:
	if db == _catalog:
		return
	_catalog = db
	for button: Button in _hire_buttons.values():
		button.free()
	_hire_buttons.clear()
	_costs.clear()
	var kinds: Array[StringName] = []
	for id: StringName in db.units:
		if db.get_unit(id).is_player_offer():
			kinds.append(id)
	kinds.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			var cost_a := db.get_unit(a).cost_gold
			var cost_b := db.get_unit(b).cost_gold
			return cost_a < cost_b or (cost_a == cost_b and String(a) < String(b))
	)
	for id in kinds:
		var def := db.get_unit(id)
		var button := Button.new()
		button.text = "%s · %d g" % [UiText.unit(id), def.cost_gold]
		button.tooltip_text = tr("%d soldiers") % def.squad_size
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(requested.emit.bind(ACTION.HIRE, id))
		_hires.add_child(button)
		_hire_buttons[id] = button
		_costs[id] = def.cost_gold


## Shows the truce of [param world] (hidden outside one); [param selected] squads may go.
func refresh(world: SimWorld, selected: int) -> void:
	var camp := world.commander.camp if world.commander != null else null
	visible = camp != null and camp.in_truce() and world.get_winner() == SimWorld.NO_WINNER
	if not visible:
		return
	# Resuming an older truce may change prices. Match the catalog used by EndlessCommand.
	bind(world.db)
	var seconds := ceili(float(camp.truce_left(world.tick)) / SimWorld.TICK_RATE)
	var economy := world.db.rules.economy
	var repair := camp.wall_repair_price()
	_title.text = tr("Truce · round %d held") % camp.rounds
	_info.text = (
		tr("War chest: %d gold · next round in %d s · repairs %d gold per section, %d for the gate")
		% [camp.gold, seconds, repair, economy.repair_cost * economy.gate_repair_multiplier]
	)
	_info.text += "\n" + tr("Powder · %d/%d") % [camp.powder, economy.base_powder]
	_powder.text = tr("Powder · %d g") % economy.powder_price
	_powder.disabled = not camp.can_buy_powder()
	_repair.disabled = camp.gold < repair
	_dismiss.disabled = selected == 0
	for id: StringName in _hire_buttons:
		_hire_buttons[id].disabled = _costs[id] > camp.gold
