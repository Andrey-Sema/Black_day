# gdlint: disable=max-file-lines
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
## A building to place on the field (a new house), as the command bar's build tiles.
signal place_requested(operation: SiegeCommand.Action, profile: StringName)

## Buildings that open the popup.
const KINDS: Array[String] = [
	"quarry",
	"market",
	"barracks",
	"house",
	CourtResidences.KIND,
	"tenement",
	"tiltyard",
	"school",
	"smithy",
	"infirmary",
	"war_school",
	"chapel",
	"cathedral",
]
## Field px around a building's footprint that still count as a click on it (its picture
## rises above the footprint).
const PICK_MARGIN: float = 14.0
const DEFAULT_WIDTH: float = 380.0
const MARKET_WIDTH: float = 565.0
const MARKET_STAPLES: int = 3
const TITLES: Dictionary[String, String] = {
	"quarry": "Quarry",
	"market": "Market",
	"barracks": "Barracks",
	"house": "House",
	CourtResidences.KIND: "House",
	"tenement": "Tenement",
	"tiltyard": "Tiltyard",
	"school": "School of bow and powder",
	"smithy": "Smithy",
	"infirmary": "Infirmary",
	"war_school": "School of War",
	"chapel": "Chapel",
	"cathedral": "Cathedral",
}

const RESERVATION_NAMES: Dictionary[String, String] = {
	"powder": "Powder supplies",
	"mana": "Mana crystals",
	"voucher": "Building vouchers",
	"book": "Military books",
}

var kind: String = ""
var _residence_point := Vector2.INF
var _title := Label.new()
var _state := Label.new()
var _note := Label.new()
var _actions := HFlowContainer.new()
var _buttons: Dictionary[String, Button] = {}
var _market_body := VBoxContainer.new()
var _market_grid := GridContainer.new()
var _market_scroll := ScrollContainer.new()
var _market_art := TextureRect.new()
var _market_cards: Array[PanelContainer] = []
var _market_captions: Array[Label] = []
var _market_offers: Array[Button] = []
var _market_level := -1
var _reserve_choice := OptionButton.new()
var _reserve_submit := Button.new()
var _reserve_note := Label.new()
var _tilt := TiltyardMenu.new()
var _clinic := ClinicMenu.new()
var _school_panel := BowSchoolPanel.new()
var _commanders := CommandersWindow.new()
var _commanders_button := Button.new()
var _equipment_window := CaptainEquipmentWindow.new()
var _equipment_button := Button.new()
var _at := Vector2.ZERO
var _viewport_size := Vector2.ZERO


func _init() -> void:
	visible = false
	custom_minimum_size.x = DEFAULT_WIDTH
	minimum_size_changed.connect(_fit_market_after_layout)
	var style := UiTheme.panel_style(10.0, 0.96, true, 2)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	_title.add_theme_font_size_override("font_size", 19)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	# Keep the equipment link in the header; a new action row overflows short markets.
	header.add_child(_equipment_button)
	_equipment_button.focus_mode = Control.FOCUS_NONE
	_equipment_button.hide()
	_equipment_button.pressed.connect(_open_equipment)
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
	body.add_child(_market_body)
	_build_market()
	body.add_child(_tilt)
	_tilt.promoted.connect(func(choice: String) -> void: requested.emit("promote", choice))
	body.add_child(_clinic)
	_clinic.treated.connect(func(choice: String) -> void: requested.emit("treat", choice))
	body.add_child(_school_panel)
	_school_panel.research.connect(
		func(stage: int) -> void: requested.emit("school_research", str(stage))
	)
	_commanders_button.text = "Train squads and captains"
	_commanders_button.focus_mode = Control.FOCUS_NONE
	_commanders_button.hide()
	_commanders_button.pressed.connect(_commanders.open_school)
	body.add_child(_commanders_button)
	body.add_child(_actions)
	add_child(_commanders)
	_commanders.requested.connect(requested.emit)
	add_child(_equipment_window)
	_equipment_window.requested.connect(requested.emit)
	_add("crew_less", "− Worker", "crew", "-1", "Bring a quarry worker back to the houses.")
	_add("crew_more", "+ Worker", "crew", "1", "Send a townsman to work the quarry.")
	_add("smithy_less", "− Worker", "smithy_crew", "-1", "Release a smithy worker.")
	_add("smithy_more", "+ Worker", "smithy_crew", "1", "Assign a townsman to the smithy.")
	_add("smithy_up", "Upgrade", "build", "smithy", "Raise the smithy a level.")
	_add("market_up", "Upgrade", "build", "market", "Raise the market a level.")
	_add(
		"barracks_up",
		"Raise a barracks",
		"barracks_upgrade",
		"",
		"Raise one barracks to level 2: more squads in the keep."
	)
	_add(
		"house_up",
		"Build a house",
		"build",
		"house",
		"Place another house: in the courtyard or outside the walls."
	)
	_buttons["house_up"].pressed.connect(_place_house)
	_add("repeat", "Hire like yesterday", "repeat_hires", "", "Hire yesterday's squads again.")
	var army := Button.new()
	army.focus_mode = Control.FOCUS_NONE
	army.text = "Hire troops"
	army.tooltip_text = "Open the army page."
	army.pressed.connect(func() -> void: page_requested.emit(&"army"))
	_actions.add_child(army)
	_buttons["army"] = army


func _add(
	key: String, text: String, action: String, argument: String, tip: String, parent: Control = null
) -> void:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.text = text
	button.tooltip_text = tip
	if key != "house_up":  # a house is placed on the field (_place_house), not raised in place
		button.pressed.connect(func() -> void: requested.emit(action, argument))
	(parent if parent != null else _actions).add_child(button)
	_buttons[key] = button


func _place_house() -> void:
	hide()
	place_requested.emit(SiegeCommand.Action.BUILD_BUILDING, &"house")


## The interactive keep building under [param canvas_point] (battlefield canvas), or null.
static func building_at(
	world: SimWorld, canvas_point: Vector2, plots: Array[CitadelBuildings.Plot] = []
) -> SiegeBuilding:
	if world.siege == null:
		return null
	var drawn := plots if not plots.is_empty() else CitadelBuildings.fit_plots(world.siege)
	var point := BattleSpace.PROJECTION.affine_inverse() * canvas_point
	# A high facade can cover the bounding box of a neighbouring foundation. Choose the
	# exact site first, then use the sprites to extend selection upward without stealing it.
	var base := _site_at(drawn, point, 0.0)
	if base != null:
		return base
	for i in range(drawn.size() - 1, -1, -1):
		var plot := drawn[i]
		if (
			plot.building.kind in KINDS
			and plot.building.hp > 0
			and plot.body().has_point(canvas_point)
		):
			return plot.building
	return _site_at(drawn, point, PICK_MARGIN)


static func _site_at(
	drawn: Array[CitadelBuildings.Plot], point: Vector2, margin: float
) -> SiegeBuilding:
	var closest: SiegeBuilding
	var distance := INF
	for plot in drawn:
		var building := plot.building
		if building.kind not in KINDS or building.hp <= 0:
			continue
		if SiegeBuilding.footprint(building.point).grow(margin).has_point(point):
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
	_residence_point = building.point if building.kind == CourtResidences.KIND else Vector2.INF
	return true


## Opens the popup of building [param which] next to [param at] (viewport pixels).
func open(which: String, at: Vector2, viewport_size: Vector2) -> void:
	kind = which
	_at = at
	_viewport_size = viewport_size
	custom_minimum_size.x = (
		minf(MARKET_WIDTH, viewport_size.x - 16.0) if which == "market" else DEFAULT_WIDTH
	)
	if which == "market":
		_market_grid.columns = 3 if viewport_size.x >= MARKET_WIDTH + 16.0 else 2
		_market_scroll.custom_minimum_size.y = clampf(viewport_size.y - 310.0, 106.0, 270.0)
	_market_level = -1
	_market_body.visible = false
	_tilt.visible = which == "tiltyard"
	_clinic.visible = which == "infirmary"
	_school_panel.visible = which == "school"
	_commanders.hide()
	_commanders_button.visible = which == "war_school"
	_equipment_button.hide()
	_equipment_window.hide()
	_reserve_choice.select(0)
	# Changing buildings switches the action set. Never hide active buttons during
	# refresh(), since a refresh can fall between mouse down and mouse up.
	for key: String in _buttons:
		_buttons[key].hide()
	visible = true
	_reposition()


## Wrapped captions compute their height after the card widths have been assigned. Fit
## again after layout so opening near the bottom never keeps the old, taller bounds.
func _fit_market_after_layout() -> void:
	if visible and kind not in ["quarry", "barracks"]:
		_reposition.call_deferred()


func _reposition() -> void:
	reset_size()
	var spot := _at + Vector2(24.0, -40.0)
	spot.x = clampf(spot.x, 8.0, maxf(8.0, _viewport_size.x - size.x - 8.0))
	spot.y = clampf(spot.y, 12.0, maxf(12.0, _viewport_size.y - size.y - 12.0))
	position = spot


## Refreshes the texts and which actions are open. [param state]: the campaign (null outside
## one: the popup closes); [param world]: the battle, for the workers at work.
func refresh(state: CampaignState, world: SimWorld = null) -> void:
	_commanders.observe(state, world.db if world != null else null)
	_equipment_window.observe(state, world.db if world != null else null)
	if not visible:
		return
	if state == null or kind not in KINDS:
		visible = false
		return
	var managing := state.can_manage()
	_equipment_button.visible = kind in ["market", "smithy"]
	_equipment_button.text = (
		tr("Officer equipment market") if kind == "market" else tr("Officer equipment forge")
	)
	_equipment_button.disabled = not managing or not state.working(kind) or world == null
	_title.text = tr(TITLES[kind])
	match kind:
		"quarry":
			_quarry(state, world, managing)
		"market":
			_market(state, managing)
		"barracks":
			_barracks(state, managing)
		"house":
			_house(state, managing)
		CourtResidences.KIND:
			_residence(state, world)
		"smithy":
			_smithy(state, managing)
		"tenement":
			_tenement(state)
		"tiltyard":
			_state.text = (
				tr("Daily promotions %d/%d")
				% [Tiltyard.used(state), state.settlement_rules.tiltyard_daily_promotions]
			)
			_note.text = tr(
				"Melee infantry and cavalry train automatically. Promotions keep the squad in its branch."
			)
			_tilt.refresh(state, world.db if world != null else null)
		"infirmary":
			_state.text = _clinic.status(state)
			_note.text = _clinic.explain(state)
			_clinic.refresh(state, world.db if world != null else null)
		"school":
			_state.text = ""
			_note.text = ""
			_school_panel.refresh(state, world.db if world != null else null)
		"war_school":
			_state.text = ""
			_note.text = tr("Drills of squads, captains for hire and their doctrines.")
		"chapel", "cathedral":
			_state.text = ""
			_note.text = tr(UiHints.BUILDINGS[kind])
			return
	if not managing:
		_note.text += "\n" + tr("Orders here are given in the morning or at night.")


func _open_equipment() -> void:
	var section := (
		CaptainEquipmentWindow.Section.MARKET
		if kind == "market"
		else CaptainEquipmentWindow.Section.FORGE
	)
	_equipment_window.open_section(section)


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
	if Settlement.reserve_cap(state) == 0:
		_note.text += "\n" + tr("Build a house: townsfolk come from the houses.")
	var less := _buttons["crew_less"]
	var more := _buttons["crew_more"]
	less.visible = true
	more.visible = true
	less.disabled = not managing or state.quarry_crew <= 0
	more.disabled = not managing or state.quarry_crew >= cap or state.reserve <= 0


func _build_market() -> void:
	_market_body.hide()
	_market_body.add_theme_constant_override("separation", 7)
	_market_art.custom_minimum_size.y = 86
	_market_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_market_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_market_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_market_body.add_child(_market_art)
	_market_grid.columns = 2
	_market_grid.add_theme_constant_override("h_separation", 6)
	_market_grid.add_theme_constant_override("v_separation", 5)
	_market_body.add_child(_market_scroll)
	_market_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_market_scroll.add_child(_market_grid)
	_market_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for index in MARKET_STAPLES + TownLife.MAX_STALL:
		var frame := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = Color("221f1a")
		style.border_color = Color("6e562f")
		style.set_border_width_all(1)
		style.set_corner_radius_all(3)
		style.set_content_margin_all(5)
		frame.add_theme_stylebox_override("panel", style)
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card := VBoxContainer.new()
		card.custom_minimum_size.x = 163
		frame.add_child(card)
		var button: Button
		if index == 0:
			_add("powder", "Powder", "stock", "powder", "Buy a shipment of gunpowder.", card)
			button = _buttons["powder"]
		elif index == 1:
			_add("crystals", "Crystals", "stock", "mana", "Buy a pack of mana crystals.", card)
			button = _buttons["crystals"]
		elif index == 2:
			_add("metal", "Metal", "stock", "metal", "Buy metal for towers and armor kits.", card)
			button = _buttons["metal"]
		else:
			button = Button.new()
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_buy_offer.bind(button))
			card.add_child(button)
			_market_offers.append(button)
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var caption := Label.new()
		caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		caption.add_theme_color_override("font_color", Color("c5b490"))
		caption.add_theme_font_size_override("font_size", 13)
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(caption)
		_market_grid.add_child(frame)
		_market_cards.append(frame)
		_market_captions.append(caption)
	var reserve_row := HBoxContainer.new()
	_market_body.add_child(reserve_row)
	_reserve_choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for category in TownLife.PREORDERS:
		_reserve_choice.add_item(RESERVATION_NAMES[category])
	reserve_row.add_child(_reserve_choice)
	_reserve_submit.pressed.connect(
		func() -> void:
			requested.emit("market_preorder", TownLife.PREORDERS[_reserve_choice.selected])
	)
	reserve_row.add_child(_reserve_submit)
	_reserve_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reserve_note.add_theme_font_size_override("font_size", 13)
	_reserve_note.add_theme_color_override("font_color", Color("9fb0bd"))
	_market_body.add_child(_reserve_note)


func _buy_offer(button: Button) -> void:
	var key := str(button.get_meta("offer_key", ""))
	if not key.is_empty() and not button.disabled:
		requested.emit("stall", key)


func _preorder(state: CampaignState, working: bool) -> void:
	var pending := state.market_preorder
	for index in TownLife.PREORDERS.size():
		var category := TownLife.PREORDERS[index]
		var label := tr(RESERVATION_NAMES[category])
		if _reserve_choice.get_item_text(index) != label:
			_reserve_choice.set_item_text(index, label)
	_reserve_submit.text = tr("Reserve for dawn")
	_reserve_submit.disabled = not working or not pending.is_empty()
	_reserve_choice.disabled = _reserve_submit.disabled
	_reserve_note.text = (
		tr("Reserved for dawn: %s. Pay only on purchase.") % tr(RESERVATION_NAMES[pending])
		if not pending.is_empty()
		else tr("One reservation for dawn. Reserve supplies for 20% less.")
	)


func _market(state: CampaignState, managing: bool) -> void:
	var level := state.building_count("market")
	var slots := TownLife.offer_slots(state)
	var working := managing and state.working("market")
	_market_body.show()
	_market_art.texture = (
		CitadelBuildings.MARKET_UPGRADED if level >= 2 else CitadelBuildings.BUILDINGS["market"]
	)
	_state.text = tr("Level %d · +%d gold at dawn") % [level, state.economy.market_income]
	_note.text = tr("Daily lots %d/%d · Restock at dawn") % [mini(slots, state.stall.size()), slots]
	var powder := _buttons["powder"]
	powder.show()
	powder.text = tr("Powder · %d g") % state.stock_price("powder")
	powder.disabled = (
		not working
		or state.gold < state.stock_price("powder")
		or state.powder >= state.powder_cap()
	)
	_market_captions[0].text = (
		tr("+%d powder · %d/%d in store")
		% [state.powder_shipment(), state.powder, state.powder_cap()]
	)
	var crystals := _buttons["crystals"]
	crystals.show()
	var price := Doctrine.market_price(state)
	crystals.text = (tr("Crystals · %d g") % price if price > 0 else tr("No crystals left today"))
	var rules := state.doctrine_rules
	crystals.disabled = (
		not working
		or price <= 0
		or state.gold < price
		or (rules != null and state.mana >= rules.crystal_cap)
	)
	_market_captions[1].text = (
		tr("+%d crystals · unlock doctrine ranks") % rules.market_pack
		if rules != null
		else tr("Crystals unlock doctrine ranks.")
	)
	var metal := _buttons["metal"]
	var town := state.town_rules
	metal.show()
	metal.text = tr("Metal · %d g") % state.stock_price("metal")
	metal.disabled = (
		not working
		or town == null
		or state.gold < town.metal_price
		or state.metal > town.metal_cap - town.metal_shipment
	)
	_market_captions[2].text = (
		tr("+%d metal · %d in store") % [town.metal_shipment, state.metal] if town != null else ""
	)
	for index in _market_offers.size():
		_offer_card(state, index, slots, working)
	_preorder(state, working)
	var upgrade := _buttons["market_up"]
	upgrade.visible = state.can_build("market")
	upgrade.text = tr("Upgrade · %d g") % state.building_price("market")
	upgrade.disabled = not working or state.gold < state.building_price("market")
	if _market_level != level:
		_market_level = level
		_reposition()


func _offer_card(state: CampaignState, index: int, slots: int, working: bool) -> void:
	var frame := _market_cards[index + MARKET_STAPLES]
	frame.visible = index < slots
	if not frame.visible:
		return
	var button := _market_offers[index]
	var caption := _market_captions[index + MARKET_STAPLES]
	if index >= state.stall.size():
		button.text = tr("Sold out")
		button.disabled = true
		button.set_meta("offer_key", "")
		caption.text = tr("New stock at dawn.")
		return
	var offer := state.stall[index]
	var price := TownLife.offer_price(offer)
	button.text = tr("%d g") % price
	button.set_meta("offer_key", TownLife.offer_key(offer))
	button.tooltip_text = StallText.title(offer)
	caption.text = StallText.title(offer) + "\n" + StallText.caption(state, offer)
	button.disabled = (
		not working
		or state.gold < price
		or (str(offer["kind"]) == "powder" and state.powder >= state.powder_cap())
		or (
			str(offer["kind"]) == "mana"
			and (
				Doctrine.market_price(state) <= 0 or state.mana >= state.doctrine_rules.crystal_cap
			)
		)
	)


func _smithy(state: CampaignState, managing: bool) -> void:
	var rules := state.town_rules
	if rules == null:
		return
	var level := state.building_count("smithy")
	_state.text = (
		tr("Smithy %d/%d · %d metal in store")
		% [level, state.building_limit("smithy"), state.metal]
	)
	_note.text = (
		tr("Workers %d/%d · free townsfolk %d")
		% [state.smithy_crew, rules.smithy_crew_cap, state.reserve]
	)
	if not state.working("market"):
		_note.text += "\n" + tr("The smithy needs a working market.")
	else:
		var dawn := state.day + 1
		_note.text += "\n" + tr("Metal at dawn: +%d") % CampaignSmithy.metal_at_dawn(state, dawn)
		if CampaignSmithy.full(state, dawn):
			var span := CampaignSmithy.income_range(state)
			_note.text += "\n" + tr("Smithy sales at dawn: %d–%d gold") % [span.x, span.y]
		else:
			_note.text += "\n" + tr("Two workers unlock sales and garrison armor.")
	var less := _buttons["smithy_less"]
	var more := _buttons["smithy_more"]
	var upgrade := _buttons["smithy_up"]
	less.visible = true
	more.visible = true
	less.disabled = not managing or state.smithy_crew <= 0
	more.disabled = not managing or state.smithy_crew >= rules.smithy_crew_cap or state.reserve <= 0
	upgrade.visible = state.can_build("smithy")
	upgrade.text = tr("Upgrade · %d g") % state.building_price("smithy")
	upgrade.disabled = not managing or state.gold < state.building_price("smithy")


func _barracks(state: CampaignState, managing: bool) -> void:
	_state.text = (
		tr("Squads %d/%d · barracks %d")
		% [state.roster.size(), state.squad_cap(), state.building_count("barracks")]
	)
	_note.text = tr("Barracks drill: +2 attack and armor. Up to six squads, lowest tier first.")
	_note.text += "\n" + tr("Priority: melee infantry, then cavalry, then foot shooters.")
	var army := _buttons["army"]
	army.visible = true
	army.disabled = not managing
	var repeat := _buttons["repeat"]
	repeat.visible = true
	repeat.disabled = not managing or state.hires_yesterday.is_empty()
	var raised := BarracksUpgrade.raised(state)
	_note.text += (
		"\n"
		+ (
			tr("Level 2 barracks: %d/%d · +%d squads each")
			% [raised, state.building_count("barracks"), state.economy.barracks_upgrade_squads]
		)
	)
	var upgrade := _buttons["barracks_up"]
	upgrade.visible = BarracksUpgrade.can_raise(state)
	upgrade.text = tr("Raise a barracks · %d g") % BarracksUpgrade.price(state)
	upgrade.disabled = not managing or state.gold < BarracksUpgrade.price(state)


func _residence(state: CampaignState, world: SimWorld) -> void:
	_state.text = tr("Level 1 · Townsfolk: %d") % TownLife.population(state)
	_note.text = tr("Existing residence. Cannot be upgraded.")
	if world != null and world.siege != null:
		for building in world.siege.works.buildings:
			if building.kind == CourtResidences.KIND and building.point == _residence_point:
				_state.text += " · %d/%d HP" % [building.hp, building.max_hp]
				break


func _house(state: CampaignState, managing: bool) -> void:
	var level := Settlement.house_level(state)
	var limit := state.building_limit("house")
	var capacity := Settlement.reserve_cap(state)
	var current_tier := Settlement.refill_tier(level)
	_state.text = (
		tr("Houses %d/%d · townsfolk %d/%d") % [level, limit, TownLife.population(state), capacity]
	)
	_note.text = (
		tr("Free reservists: %d. They refill squads up to tier %d or work the quarry.")
		% [state.reserve, current_tier]
	)
	if level < limit:
		var next_tier := Settlement.refill_tier(level + 1)
		var next_cap := Settlement.housing_capacity(state.settlement_rules, level + 1)
		_note.text += (
			"\n" + tr("Next house: %d townsfolk, squads up to tier %d.") % [next_cap, next_tier]
		)
	var upgrade := _buttons["house_up"]
	upgrade.visible = state.can_build("house")
	upgrade.text = tr("Build a house · %d g") % state.building_price("house")
	upgrade.disabled = not managing or state.gold < state.building_price("house")


func _tenement(state: CampaignState) -> void:
	_state.text = (
		tr("Tenements %d/%d · %d g per morning")
		% [
			state.building_count("tenement"),
			state.building_limit("tenement"),
			Settlement.paying_tenements(state) * state.economy.tenement_daily,
		]
	)
	_note.text = tr("Each housing level supports one tenement. Extra tenements do not earn gold.")
