class_name BuildingPopup
extends PanelContainer
## Opens where the player clicks a keep building (0.20.0, a playtest: "make the market, the
## barracks and the quarry interactive"). The quarry takes townsfolk to work it (they mend
## walls and towers in battle, Settlement.quarry_workers); the market sells powder and mana
## crystals and grows a level; the barracks shows the squads it houses and opens the army
## page. Every action goes through the campaign's requests (CampaignFlow), like the command
## bar's, so the rules and reasons are the same. In battle the popup only shows.

signal requested(action: String, argument: String)
signal page_requested(id: StringName)

## Buildings that open the popup.
const KINDS: Array[String] = ["quarry", "market", "barracks"]
## Field px around a building's footprint that still count as a click on it (its picture
## rises above the footprint).
const PICK_MARGIN: float = 14.0
const TITLES: Dictionary[String, String] = {
	"quarry": "Quarry",
	"market": "Market",
	"barracks": "Barracks",
}

var kind: String = ""
var _title := Label.new()
var _state := Label.new()
var _note := Label.new()
var _actions := HFlowContainer.new()
var _buttons: Dictionary[String, Button] = {}


func _init() -> void:
	visible = false
	custom_minimum_size.x = 380
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172028")
	style.border_color = Color("c8a45a")
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title.add_theme_font_size_override("font_size", 19)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := Button.new()
	close.text = "✕"
	close.tooltip_text = "Close (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(hide)
	header.add_child(close)
	_state.add_theme_color_override("font_color", Color("e6d6a8"))
	body.add_child(_state)
	_note.add_theme_color_override("font_color", Color("9fb0bd"))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.x = 360
	body.add_child(_note)
	body.add_child(_actions)
	_add("crew_less", "− Worker", "crew", "-1", "Bring a quarry worker back to the houses.")
	_add("crew_more", "+ Worker", "crew", "1", "Send a townsman to work the quarry.")
	_add("powder", "Powder", "stock", "powder", "Buy a shipment of gunpowder.")
	_add("crystals", "Crystals", "stock", "mana", "Buy a pack of mana crystals.")
	_add("market_up", "Upgrade", "build", "market", "Raise the market a level.")
	_add("repeat", "Hire like yesterday", "repeat_hires", "", "Hire yesterday's squads again.")
	var army := Button.new()
	army.focus_mode = Control.FOCUS_NONE
	army.text = "Hire troops"
	army.tooltip_text = "Open the army page."
	army.pressed.connect(func() -> void: page_requested.emit(&"army"))
	_actions.add_child(army)
	_buttons["army"] = army


func _add(key: String, text: String, action: String, argument: String, tip: String) -> void:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.text = text
	button.tooltip_text = tip
	button.pressed.connect(func() -> void: requested.emit(action, argument))
	_actions.add_child(button)
	_buttons[key] = button


## The interactive keep building under [param canvas_point] (battlefield canvas), or null.
static func building_at(
	world: SimWorld, canvas_point: Vector2, plots: Array[CitadelBuildings.Plot] = []
) -> SiegeBuilding:
	if world.siege == null:
		return null
	var drawn := plots if not plots.is_empty() else CitadelBuildings.fit_plots(world.siege)
	for i in range(drawn.size() - 1, -1, -1):
		var plot := drawn[i]
		if (
			plot.building.kind in KINDS
			and plot.building.hp > 0
			and plot.body().has_point(canvas_point)
		):
			return plot.building
	var point := BattleSpace.PROJECTION.affine_inverse() * canvas_point
	var closest: SiegeBuilding
	var distance := INF
	for plot in drawn:
		var building := plot.building
		if building.kind not in KINDS or building.hp <= 0:
			continue
		if SiegeBuilding.footprint(building.point).grow(PICK_MARGIN).has_point(point):
			var next := building.point.distance_squared_to(point)
			if next < distance:
				distance = next
				closest = building
	return closest


## A click on a keep building (not on a soldier) opens its popup. True when opened.
func try_open(
	world: SimWorld,
	point: Vector2,
	at: Vector2,
	viewport_size: Vector2,
	plots: Array[CitadelBuildings.Plot] = []
) -> bool:
	if world.siege == null or world.attacker_controlled:
		return false
	if Selection.unit_at(world.units, point, BattleSpace.PROJECTION, 1.0, 0) != null:
		return false
	var building := building_at(world, point, plots)
	if building == null:
		return false
	open(building.kind, at, viewport_size)
	return true


## Opens the popup of building [param which] next to [param at] (viewport pixels).
func open(which: String, at: Vector2, viewport_size: Vector2) -> void:
	kind = which
	# Changing buildings switches the action set. Never hide active buttons during
	# refresh(), since a refresh can fall between mouse down and mouse up.
	for key: String in _buttons:
		_buttons[key].hide()
	visible = true
	reset_size()
	var spot := at + Vector2(24.0, -40.0)
	spot.x = clampf(spot.x, 8.0, viewport_size.x - size.x - 8.0)
	spot.y = clampf(spot.y, 60.0, viewport_size.y - size.y - 260.0)
	position = spot


## Refreshes the texts and which actions are open. [param state]: the campaign (null outside
## one: the popup closes); [param world]: the battle, for the workers at work.
func refresh(state: CampaignState, world: SimWorld = null) -> void:
	if not visible:
		return
	if state == null or kind not in KINDS:
		visible = false
		return
	var managing := state.can_manage()
	_title.text = tr(TITLES[kind])
	match kind:
		"quarry":
			_quarry(state, world, managing)
		"market":
			_market(state, managing)
		"barracks":
			_barracks(state, managing)
	if not managing:
		_note.text += "\n" + tr("Orders here are given in the morning or at night.")


func _quarry(state: CampaignState, world: SimWorld, managing: bool) -> void:
	var cap := Settlement.crew_cap(state)
	_state.text = (
		tr("Workers %d/%d · free townsfolk %d") % [state.quarry_crew, cap, state.reserve]
	)
	_note.text = (
		tr("Every worker mends walls and towers in battle (%d hp a minute) and puts out fires.")
		% (state.settlement_rules.quarry_wall_per_minute if state.settlement_rules != null else 0)
	)
	if world != null and world.siege != null and not managing:
		_note.text += "\n" + tr("At work now: %d") % world.siege.quarry_workers
	if Settlement.house_level(state) == 0:
		_note.text += "\n" + tr("Build a house: townsfolk come from the houses.")
	var less := _buttons["crew_less"]
	var more := _buttons["crew_more"]
	less.visible = true
	more.visible = true
	less.disabled = not managing or state.quarry_crew <= 0
	more.disabled = not managing or state.quarry_crew >= cap or state.reserve <= 0


func _market(state: CampaignState, managing: bool) -> void:
	var level := state.building_count("market")
	_state.text = tr("Level %d · +%d gold at dawn") % [level, state.economy.market_income]
	_note.text = tr("The market feeds the town and sells powder and mana crystals.")
	var powder := _buttons["powder"]
	powder.visible = true
	powder.text = tr("Powder · %d g") % state.stock_price("powder")
	powder.disabled = not managing or state.gold < state.stock_price("powder")
	var crystals := _buttons["crystals"]
	crystals.visible = true
	var price := Doctrine.market_price(state)
	crystals.text = (tr("Crystals · %d g") % price if price > 0 else tr("No crystals left today"))
	crystals.disabled = not managing or price <= 0 or state.gold < price
	var upgrade := _buttons["market_up"]
	upgrade.visible = state.can_build("market")
	upgrade.text = tr("Upgrade · %d g") % state.building_price("market")
	upgrade.disabled = not managing or state.gold < state.building_price("market")


func _barracks(state: CampaignState, managing: bool) -> void:
	_state.text = (
		tr("Squads %d/%d · barracks %d")
		% [state.roster.size(), state.squad_cap(), state.building_count("barracks")]
	)
	_note.text = tr("Every barracks houses more squads. Hire them on the army page.")
	var army := _buttons["army"]
	army.visible = true
	army.disabled = not managing
	var repeat := _buttons["repeat"]
	repeat.visible = true
	repeat.disabled = not managing or state.hires_yesterday.is_empty()
