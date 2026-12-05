class_name CampaignPanel
extends PanelContainer
## Campaign day at the top left (day, stocks, the coming wave, notices and the day's next
## step), and two pages of the bottom command bar: the army (hire, dismiss, equip heroes)
## and the keep (buildings, supplies, banner). Every choice is its own button with a price.

signal requested(action: String, argument: String)
signal place_requested(action: SiegeCommand.Action, kind: StringName)
## A tile on the keep page that leads to another command bar page (the towers).
signal page_requested(id: StringName)

const PHASE := CampaignState.Phase
## Summary colour per CampaignBattle.Rating: Normal, Good, Excellent.
const RATING_COLORS: Array[Color] = [Color("d8dde2"), Color("9fd36b"), Color("f0c95a")]
## The army page's own "class": the roster with dismiss, gear and hero paths.
const SQUADS: StringName = &"squads"
const CLASS_SIZE := Vector2(100, 38)
## The keep page's fixed tiles (_fixed_tiles), in order.
const FIX_POWDER: int = 0
const FIX_REPAIR: int = 1
const FIX_TOWERS: int = 2
const FIX_FORTIFY: int = 3
const FIX_DEMOLISH: int = 4
const KEEP_GROUPS: Dictionary[StringName, String] = {
	&"buildings": "Building in the keep",
	&"supplies": "Supplies",
	&"repair": "Repairs",
	&"build": "Towers",
}

## Command bar pages, filled in _ready() and mounted by BattleHud.
## Doctrines bought with mana crystals (0.18.0): opened by the "Doctrines" button.
var doctrines := DoctrineWindow.new()
var army_page := VBoxContainer.new()
## Buttons by action ("advance", "doctrines", "hire": the first hire tile) for the tutorial.
var action_buttons: Dictionary[String, Button] = {}
var keep_page := VBoxContainer.new()
var _header := Label.new()
var _stocks := Label.new()
## The player's gold, large and in gold; the enemy's war chest (_preview) is red (0.18.0).
var _gold := Label.new()
var _dawn := Label.new()
var _preview := Label.new()
var _notice := Label.new()
## The hard mode's "reinforcements are near" banner (CampaignState.reinforcement_banner).
var _reinforcements := Label.new()
var _building_row := UiTiles.flow()
var _hire_buttons: Array[Button] = []
var _building_tiles: Array[Button] = []
## The market stall's offers (TownLife), rebuilt with the building tiles.
var _stall_tiles: Array[Button] = []
var _fixed_tiles: Array[Button] = []
## Shown while traitors' damage keeps the gate open (CampaignState.gate_broken).
var _gate_tile: Button
var _class_buttons: Dictionary[StringName, Button] = {}
var _class_pages: Dictionary[StringName, Container] = {}
var _class: StringName = &"infantry"
var _card := StatCard.new()
var _keep_card := StatCard.new()
var _state: CampaignState
var _db: GameDB
var _manage_buttons: Array[Button] = []
var _roster := OptionButton.new()
var _gear := OptionButton.new()
var _banner := OptionButton.new()
var _advance: Button
var _load: Button
var _retry: Button
var _repeat: Button
var _prepare: Button
var _study: Button
## Townsfolk (Settlement): reservists and quarry crew at hand.
var _townsfolk := Label.new()


func _ready() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.125, 0.157, 0.88)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	var body := VBoxContainer.new()
	add_child(body)
	_header.add_theme_font_size_override("font_size", 20)
	body.add_child(_header)
	_gold.add_theme_font_size_override("font_size", 24)
	_gold.add_theme_color_override("font_color", Color("f2c94c"))
	body.add_child(_gold)
	_dawn.add_theme_color_override("font_color", Color("d8c79a"))
	_dawn.tooltip_text = "What the next dawn brings: income, then the garrison's upkeep and food."
	_dawn.mouse_filter = Control.MOUSE_FILTER_PASS
	body.add_child(_dawn)
	body.add_child(_stocks)
	body.add_child(_preview)
	var actions := UiTiles.add_row(body)
	_advance = _button(actions, "Start assault", "advance")
	_advance.tooltip_text = "Finish preparations and move on to the next part of the day."
	_retry = _button(actions, "Retry day", "retry")
	_retry.tooltip_text = "Return to this day's morning preparations and try again."
	_load = _button(actions, "Load checkpoint", "load")
	_prepare = _button(actions, "Prepare as yesterday", "prepare")
	_prepare.tooltip_text = (
		"Repair the walls, rebuild the last battle's towers and traps, then hire"
		+ " yesterday's squads, as gold allows."
	)
	_manage_buttons.append(_prepare)
	_repeat = _button(actions, "Hire like yesterday", "repeat_hires")
	_repeat.tooltip_text = "Hire the same squads as on the previous morning, as gold allows."
	_load.tooltip_text = "Load the last saved day."
	_study = _button(actions, "Doctrines", "doctrines")
	_study.tooltip_text = "Spend mana crystals on lasting upgrades of the army, keep and house."
	add_child(doctrines)
	requested.connect(doctrines.listen)
	doctrines.requested.connect(requested.emit)
	body.add_child(_reinforcements)
	_reinforcements.add_theme_color_override("font_color", Color("f2c94c"))
	_reinforcements.add_theme_font_size_override("font_size", 17)
	_reinforcements.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reinforcements.custom_minimum_size.x = 390
	body.add_child(_notice)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.x = 390
	_build_army()
	_build_keep()


func _build_army() -> void:
	var split := _split(army_page, _card)
	var classes := UiTiles.flow()
	split.add_child(classes)
	var group := ButtonGroup.new()
	for kind: StringName in UiTiles.TROOP_CLASSES + [SQUADS]:
		var title := "Your squads" if kind == SQUADS else UiTiles.CLASS_TITLES[kind]
		var toggle := UiTiles.tile(title, "", kind, CLASS_SIZE)
		toggle.add_theme_font_size_override("font_size", 15)
		UiTiles.set_icon(toggle, UiIcons.section(kind))
		toggle.toggle_mode = true
		toggle.button_group = group
		toggle.pressed.connect(show_class.bind(kind))
		classes.add_child(toggle)
		_class_buttons[kind] = toggle
		var page: Container = _squads_page() if kind == SQUADS else UiTiles.flow()
		page.visible = false
		split.add_child(page)
		_class_pages[kind] = page
	for picker: OptionButton in [_roster, _gear, _banner]:
		picker.focus_mode = Control.FOCUS_NONE
	_roster.item_selected.connect(func(_index: int) -> void: _show_roster_card())
	show_class(&"infantry")


## Roster management: dismiss a squad, equip and train heroes.
func _squads_page() -> VBoxContainer:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", UiTiles.GAP)
	var roster_row := UiTiles.add_row(page)
	UiTiles.add_caption(roster_row, "Squad:")
	roster_row.add_child(_roster)
	var dismiss := _tile(roster_row, "Dismiss", &"danger", "dismiss", _roster)
	dismiss.tooltip_text = "Send the chosen squad home (frees a squad slot)."
	_manage_buttons.append(dismiss)
	var heroes := UiTiles.add_row(page)
	UiTiles.add_caption(heroes, "Hero gear:")
	heroes.add_child(_gear)
	var equip := UiTiles.tile("Equip hero", "", &"upgrade", UiTiles.SMALL_SIZE)
	equip.tooltip_text = "Buy the chosen gear for the hero chosen in your squads."
	equip.pressed.connect(
		func() -> void:
			requested.emit(
				"gear", "%s %s" % [UiTiles.picker_value(_roster), UiTiles.picker_value(_gear)]
			)
	)
	heroes.add_child(equip)
	_manage_buttons.append(equip)
	var paths := UiTiles.add_row(page)
	UiTiles.add_caption(paths, "Veteran hero's path:")
	for entry: Array in [
		["steady", "Steady", "The hero's own squad never wavers."],
		["inspiring", "Inspiring", "Squads near the hero stand firmer, a legend twice as much."],
	]:
		var path := str(entry[0])
		var button := UiTiles.tile(str(entry[1]), "", &"heroes", UiTiles.TILE_SIZE)
		button.tooltip_text = str(entry[2])
		button.pressed.connect(
			func() -> void:
				requested.emit("mastery", "%s %s" % [UiTiles.picker_value(_roster), path])
		)
		paths.add_child(button)
		_manage_buttons.append(button)
	var town := UiTiles.add_row(page)
	UiTiles.add_caption(town, "Townsfolk:")
	town.add_child(_townsfolk)
	for entry: Array in [
		["refill", "Refill squad", "A reservist joins the chosen squad (morning, houses)."],
		["tiltyard", "Tiltyard", "Drill the chosen foot or horse squad for good (tiltyard)."],
		["school", "School", "Drill the chosen shooter squad for good (school of bow and powder)."],
	]:
		var drill := _tile(town, str(entry[1]), &"heroes", str(entry[0]), _roster)
		drill.tooltip_text = str(entry[2])
		_manage_buttons.append(drill)
	var more := _tile(town, "Quarry +1", &"repair", "crew", null, "1")
	more.tooltip_text = "Send a reservist to work the quarry."
	var fewer := _tile(town, "Quarry -1", &"repair", "crew", null, "-1")
	fewer.tooltip_text = "Bring a quarry worker back to the houses."
	_manage_buttons.append_array([more, fewer])
	return page


## Shows the hire tiles of troop class [param kind] (or the squads page).
func show_class(kind: StringName) -> void:
	_class = kind
	for key: StringName in _class_pages:
		_class_pages[key].visible = key == kind
		_class_buttons[key].set_pressed_no_signal(key == kind)
	var tiles := _class_pages[kind].get_children()
	if kind == SQUADS:
		_show_roster_card()
	elif not tiles.is_empty():
		(tiles[0] as Button).mouse_entered.emit()


## The card of the squad chosen in the roster list.
func _show_roster_card() -> void:
	if _state == null or _db == null:
		return
	var id := UiTiles.picker_value(_roster)
	for row: Dictionary in _state.roster:
		if str(DataConvert.to_int(row["id"])) == id:
			var def := _db.get_unit(StringName(str(row["kind"])))
			_card.show_unit(def, _state.hire_price(def), _db)


func _build_keep() -> void:
	var split := _split(keep_page, _keep_card)
	split.add_child(_building_row)
	var powder := _tile(_building_row, "Buy powder", &"supplies", "stock", null, "powder")
	powder.tooltip_text = "Gunpowder for arquebusiers, musketeers and cannon towers."
	var repair := _tile(_building_row, "Repair walls", &"repair", "repair_all")
	repair.tooltip_text = "Repair every damaged wall section and tower, as gold allows."
	var towers := UiTiles.tile("Towers", "on the wall", &"build")
	towers.tooltip_text = "Open the towers page, choose a tower, then click a spot on the field."
	towers.pressed.connect(func() -> void: page_requested.emit(&"towers"))
	_building_row.add_child(towers)
	var fortify := _tile(_building_row, "Fortify as before", &"build", "fortify")
	fortify.tooltip_text = "Build again the towers, upgrades and traps of the last battle."
	var demolish := UiTiles.tile("Demolish", "wall, tower or building", &"build")
	demolish.tooltip_text = UiHints.DEMOLISH
	demolish.pressed.connect(place_requested.emit.bind(SiegeCommand.Action.DEMOLISH, &""))
	_building_row.add_child(demolish)
	_manage_buttons.append_array([powder, repair, fortify, demolish])
	_fixed_tiles = [powder, repair, towers, fortify, demolish]
	var pictures: Array[Texture2D] = [
		UiIcons.building("powder"),
		UiIcons.section(&"wall_piece"),
		UiIcons.section(&"towers"),
		UiIcons.section(&"towers"),
		UiIcons.section(&"wall_piece"),
	]
	for index in _fixed_tiles.size():
		UiTiles.set_icon(_fixed_tiles[index], pictures[index])
	for tile: Button in _fixed_tiles:
		tile.mouse_entered.connect(_describe_tile.bind(tile))
	_gate_tile = _tile(_building_row, "Repair the gate", &"repair", "repair_gate")
	_gate_tile.tooltip_text = UiHints.GATE_BROKEN
	UiTiles.set_icon(_gate_tile, UiIcons.section(&"walls"))
	_gate_tile.mouse_entered.connect(_describe_tile.bind(_gate_tile))
	_gate_tile.visible = false
	_manage_buttons.append(_gate_tile)
	var banner := UiTiles.add_row(split)
	UiTiles.add_caption(banner, "Banner:")
	banner.add_child(_banner)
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
	var tint := Color("eed2a7") if state.story_assault else SiegeView.ENEMY_RED
	_preview.add_theme_color_override("font_color", tint)
	_banner.select(state.heraldry)
	if _gear.item_count == 0:
		for item in range(1, HeroProgress.GEAR_NAMES.size()):
			var label := tr(HeroProgress.GEAR_NAMES[item])
			UiTiles.picker_item(
				_gear, "%s · %dg" % [label, HeroProgress.gear_cost(db, item)], str(item)
			)
	_state = state
	_db = db
	_bind_hires(db, state)
	_bind_buildings(state)
	var selected_squad := UiTiles.picker_value(_roster)
	_roster.clear()
	for row: Dictionary in state.roster:
		var kind := UiText.unit(StringName(str(row["kind"])))
		if row.has("name"):
			var grade := HeroProgress.level(DataConvert.to_int(row.get("xp")), db.rules.progress)
			kind = "%s · %s · V%d" % [row["name"], kind, mini(3, grade - 1)]
		var fit := DataConvert.to_int(row["fit"])
		var wounded: Array = row["wounded"]
		var label := tr("%s · %d fit, %d wounded") % [kind, fit, wounded.size()]
		var def := db.get_unit(StringName(str(row["kind"])))
		if def.has_tag(&"hero"):
			var rank := HeroProgress.level(DataConvert.to_int(row.get("xp")), db.rules.progress)
			label += (
				" · L%d %s" % [rank, HeroProgress.GEAR_NAMES[DataConvert.to_int(row.get("gear"))]]
			)
		if row.has(Settlement.DRILL):
			label += " · " + tr(str(row[Settlement.DRILL]).capitalize())
		UiTiles.picker_item(_roster, label, str(DataConvert.to_int(row["id"])))
	UiTiles.picker_select(_roster, selected_squad)


## One tile per hireable unit on the page of its class, cheapest first.
func _bind_hires(db: GameDB, state: CampaignState) -> void:
	for kind: StringName in UiTiles.TROOP_CLASSES:
		UiTiles.clear(_class_pages[kind])
	_hire_buttons.clear()
	var hireable: Array[UnitDef] = []
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.is_hireable() and (not state.story_assault or StoryAssault.eligible(def)):
			hireable.append(def)
	hireable.sort_custom(
		func(a: UnitDef, b: UnitDef) -> bool:
			var price_a := state.hire_price(a)
			var price_b := state.hire_price(b)
			return price_a < price_b or (price_a == price_b and String(a.id) < String(b.id))
	)
	for def in hireable:
		var price := state.hire_price(def)
		var kind := UiTiles.troop_class(def)
		var page := _class_pages[kind]
		var hire := _tile(page, UiText.unit(def.id), kind, "hire", null, String(def.id))
		hire.text += "\n" + tr("%d g") % price
		UiTiles.set_icon(hire, UiIcons.unit(def))
		UiTiles.fit(hire)
		hire.set_meta("hint", UiText.unit_summary(def))
		hire.set_meta("price", price)
		hire.set_meta("unit", String(def.id))
		hire.mouse_entered.connect(_card.show_unit.bind(def, price, db))
		_hire_buttons.append(hire)
	action_buttons["hire"] = _hire_buttons[0] if not _hire_buttons.is_empty() else null
	show_class(_class)


func _bind_buildings(state: CampaignState) -> void:
	for tile in _building_tiles + _stall_tiles:
		_building_row.remove_child(tile)
		tile.queue_free()
	_building_tiles.clear()
	_stall_tiles.clear()
	for building: String in CampaignState.BUILDINGS:
		if not state.can_build(building):
			continue
		var title := tr(building.capitalize())
		var limit := state.building_limit(building)
		if limit > 1:  # built of allowed (0.18.0: it showed the next one's number, 1/2 with none)
			title += " %d/%d" % [state.building_count(building), limit]
		var build := _tile(_building_row, title, &"buildings", "build", null, building)
		build.text += "\n" + tr("%d g") % state.building_price(building)
		build.set_meta("hint", UiHints.BUILDINGS.get(building, ""))
		build.set_meta("price", state.building_price(building))
		build.set_meta("building", building)
		UiTiles.set_icon(build, UiIcons.building(building))
		UiTiles.fit(build)
		build.mouse_entered.connect(_describe_tile.bind(build))
		_building_row.move_child(build, _building_tiles.size())
		_building_tiles.append(build)
	_bind_stall(state)
	_gate_tile.visible = state.gate_broken and state.event_rules != null
	if _gate_tile.visible:
		var mend := state.event_rules.gate_repair_cost
		_gate_tile.text = tr("Repair the gate") + "\n" + tr("%d g") % mend
		_gate_tile.set_meta("price", mend)
		UiTiles.fit(_gate_tile)
	var powder_price := state.stock_price("powder")
	_fixed_tiles[FIX_POWDER].text = tr("Buy powder") + "\n" + tr("%d g") % powder_price
	_fixed_tiles[FIX_POWDER].set_meta("price", powder_price)
	_fixed_tiles[FIX_REPAIR].text = tr("Repair walls") + "\n" + tr("all sections")
	_fixed_tiles[FIX_FORTIFY].text = tr("Fortify as before") + "\n" + tr("last battle")
	_fixed_tiles[FIX_DEMOLISH].text = tr("Demolish") + "\n" + tr("wall, tower or building")
	for tile in _fixed_tiles:
		UiTiles.fit(tile)
	if not _building_tiles.is_empty():
		_describe_tile(_building_tiles[0])
	elif not _fixed_tiles.is_empty():
		_describe_tile(_fixed_tiles[0])


## One tile per offer of the market stall (a market of rank 2), after the buildings.
func _bind_stall(state: CampaignState) -> void:
	for index in state.stall.size():
		var offer := state.stall[index]
		var price := DataConvert.to_int(offer["price"])
		var title := StallText.title(offer)
		var tile := _tile(_building_row, title, &"supplies", "stall", null, str(index))
		tile.text += "\n" + tr("%d g") % price
		tile.set_meta("hint", UiHints.STALL.get(str(offer["kind"]), ""))
		tile.set_meta("price", price)
		tile.set_meta("offer", index)
		UiTiles.set_icon(tile, UiIcons.building("market"))
		UiTiles.fit(tile)
		tile.mouse_entered.connect(_describe_tile.bind(tile))
		_building_row.move_child(tile, _building_tiles.size() + _stall_tiles.size())
		_stall_tiles.append(tile)


## The keep card for a building, supply, repair or towers tile.
func _describe_tile(tile: Button) -> void:
	var hint: String = tile.get_meta("hint", tile.tooltip_text)
	var price := DataConvert.to_int(tile.get_meta("price", 0))
	var rows: Array = []
	var kind := &"buildings"
	var fixed := _fixed_tiles.find(tile)
	var building := str(tile.get_meta("building", ""))
	if _state != null and not building.is_empty():
		var limit := _state.building_limit(building)
		rows = [[tr("Built"), "%d/%d" % [_state.building_count(building), limit]]]
		if building == "market" and _state.town_rules != null:
			rows.append([tr("Food each morning"), tr("%d g") % TownLife.food_cost(_state)])
		if building == "armory":
			rows.append([tr("Weapon kits"), str(_state.kits)])
		if building == "tenement":
			rows.append([tr("Per enemy killed"), tr("%d g") % _state.economy.tenement_kill_gold])
			rows.append([tr("Per morning"), tr("%d g") % _state.economy.tenement_daily])
	if _state != null and fixed == FIX_POWDER:
		kind = &"supplies"
		price = _state.stock_price("powder")
		var stored := "%d/%d" % [_state.powder, _state.powder_cap()]
		rows = [[tr("Shipment"), str(_state.economy.powder_shipment)], [tr("In store"), stored]]
	elif _state != null and fixed == FIX_REPAIR:
		kind = &"repair"
		rows = [[tr("Per section"), tr("%d g") % _state.economy.repair_cost]]
	elif fixed in [FIX_TOWERS, FIX_FORTIFY, FIX_DEMOLISH]:
		kind = &"build"
	elif tile.has_meta("offer"):
		kind = &"supplies"
		rows = StallText.rows(_state, _db, DataConvert.to_int(tile.get_meta("offer")))
	var title := tr(tile.text.get_slice("\n", 0))
	var group: String = KEEP_GROUPS.get(kind, "")
	group = tr(group)
	var cost := tr("%d g") % price if price > 0 else ""
	_keep_card.show_entry(title, cost, kind, group, rows, tr(hint), tile.icon)


func update_state(state: CampaignState, world: SimWorld, notice: String) -> void:
	var phase_name: String = PHASE.keys()[state.phase]
	_header.text = tr("Day %d/%d · %s") % [state.day, state.duration, tr(phase_name.capitalize())]
	for entry: Array in UiHints.TRIALS:
		if (state.trials & DataConvert.to_int(entry[0])) != 0:
			_header.text += " · " + tr(str(entry[1]))
	var fighting := state.phase in [PHASE.ASSAULT, PHASE.RAID]
	var powder := world.supplies.powder if fighting else state.powder
	_gold.text = tr("Your gold: %d") % UiText.campaign_gold(state, world, fighting)
	_dawn.visible = UiText.campaign_dawn_visible(state)
	if _dawn.visible:
		_dawn.text = UiText.campaign_dawn(state)
	_stocks.text = (
		tr("%d powder  ·  %d crystals  ·  %d/%d squads")
		% [powder, state.mana, state.roster.size(), state.squad_cap()]
	)
	_preview.visible = state.phase in [PHASE.MORNING, PHASE.ASSAULT, PHASE.RAID]
	if world.assault_player != null or world.commander != null:
		_preview.text = UiText.campaign_preview(state, world, fighting)
	_notice.text = UiText.campaign_notice(state, notice)
	doctrines.refresh(state, world.db)
	var rated := notice.is_empty() and state.phase == PHASE.NIGHT and state.last_rating >= 0
	var tint: Color = RATING_COLORS[state.last_rating] if rated else Color.WHITE
	_notice.add_theme_color_override("font_color", tint)
	var manage := state.can_manage()
	var morning := state.phase == PHASE.MORNING
	var banner := CampaignEvents.reinforcement_banner(state)
	_reinforcements.text = UiText.t(banner) if not banner.is_empty() else ""
	_reinforcements.visible = not state.story_assault and not banner.is_empty()
	for widget: Control in [_townsfolk, _prepare, _study]:
		widget.visible = not state.story_assault
	if state.story_assault:
		doctrines.hide()
	for button in _hire_buttons:
		var lock := ""
		if _db != null:
			lock = CampaignEvents.hire_lock(
				state, _db.get_unit(StringName(str(button.get_meta("unit", ""))))
			)
		_allow(
			button,
			morning and lock.is_empty(),
			lock if not lock.is_empty() else UiHints.HIRE_MORNING
		)
		_afford(button, state.gold)
	for button in _building_tiles + _stall_tiles:
		_allow(button, manage, UiHints.MANAGE_ONLY)
		_afford(button, state.gold)
	for button in _manage_buttons:
		_allow(button, manage, UiHints.MANAGE_ONLY)
	_banner.disabled = not manage
	_townsfolk.text = tr("%d townsfolk · %d at the quarry") % [state.reserve, state.quarry_crew]
	if state.working("armory"):
		_townsfolk.text += " · " + tr("%d weapon kits") % state.kits
	if state.hungry and state.town_rules != null and state.phase != PHASE.NIGHT:
		_stocks.text += (
			"\n"
			+ (
				tr("Hungry today: -%d%% damage, health and resolve")
				% (state.town_rules.hunger_percent)
			)
		)
	var ironman := state.has_trial(CampaignState.Trial.IRONMAN)
	_load.visible = state.story_id.is_empty() and not ironman
	_allow(_repeat, morning and not state.hires_yesterday.is_empty(), UiHints.NOTHING_YESTERDAY)
	_repeat.text = tr("Hire like yesterday (%d)") % state.hires_yesterday.size()
	_advance.visible = state.can_manage()
	_retry.visible = state.phase == PHASE.DEFEAT and not ironman
	if state.phase == PHASE.MORNING:
		_advance.text = "Launch the assault" if state.story_assault else "Start assault"
	elif state.phase == PHASE.NIGHT:
		if CampaignBattle.raid_due(state):
			_advance.text = "Defend against raid"
		else:
			_advance.text = "Finish day" if state.day == state.duration else "Next morning"


## Tiles the player cannot pay for yet stay clickable (the notice says why) but fade.
static func _afford(button: Button, gold: int) -> void:
	var price := DataConvert.to_int(button.get_meta("price", 0))
	button.modulate.a = 1.0 if price <= gold or button.disabled else 0.55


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
		func() -> void:
			_request(action, fallback if picker == null else UiTiles.picker_value(picker))
	)
	parent.add_child(button)
	action_buttons[action] = button
	return button


func _request(action: String, argument: String) -> void:
	var upgrade := (
		argument in CampaignState.LEVELED and _state != null and _state.building_count(argument) > 0
	)
	if action == "build" and argument != "castle" and not upgrade:
		place_requested.emit(SiegeCommand.Action.BUILD_BUILDING, StringName(argument))
	else:
		requested.emit(action, argument)


## A tile that sends [param action] like [method _button].
func _tile(
	parent: Control,
	label: String,
	kind: StringName,
	action: String,
	picker: OptionButton = null,
	fallback: String = ""
) -> Button:
	var button := _button(parent, label, action, picker, fallback)
	UiTiles.paint(button, kind, UiTiles.TILE_SIZE)
	button.clip_text = true
	return button


## Tiles on the left, [param card] on the right; returns the column the tiles go in.
static func _split(page: VBoxContainer, card: StatCard) -> VBoxContainer:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(body)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", UiTiles.GAP)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(column)
	body.add_child(card)
	return column
