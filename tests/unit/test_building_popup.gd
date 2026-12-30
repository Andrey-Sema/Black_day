extends TestCase
## The keep's quarry, market and barracks open a popup when clicked (0.20.0, a playtest):
## the quarry takes up to six townsfolk who mend the walls in battle.

const TRANSLATIONS := preload("res://tests/sim/test_translations.gd")

var _db: GameDB
var _state: CampaignState
var _world: SimWorld
var _popup: BuildingPopup
var _asked: Array[PackedStringArray] = []


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_state = CampaignState.start(_db, 77, 1, 0)
	_state.earn("assault", 6000)
	for kind: String in ["house", "quarry", "market", "barracks", "tiltyard", "infirmary"]:
		assert_eq(_state.build(_db, kind), "", kind)
	_world = BattleSetup.from_replay(_db, CampaignBattle.scenario(_state, _db))
	_popup = BuildingPopup.new()
	_asked.clear()
	_popup.requested.connect(
		func(action: String, argument: String) -> void:
			_asked.append(PackedStringArray([action, argument]))
	)


func test_a_click_on_each_building_opens_its_popup() -> void:
	assert_eq(_state.build(_db, "tenement"), "")
	assert_eq(_state.build(_db, "school"), "")
	assert_eq(_state.build(_db, "smithy"), "")
	assert_eq(_state.build(_db, "war_school"), "")
	assert_eq(_state.build(_db, "chapel"), "")
	assert_eq(_state.build(_db, "cathedral"), "")
	_world = BattleSetup.from_replay(_db, CampaignBattle.scenario(_state, _db))
	for kind: String in BuildingPopup.KINDS:
		if kind == CourtResidences.KIND:  # not a purchased building; tested in its own court below
			continue
		var building := _building(kind)
		assert_true(building != null, "%s stands in the keep" % kind)
		if building == null:
			continue
		var canvas := BattleSpace.PROJECTION * building.point
		assert_eq(BuildingPopup.building_at(_world, canvas), building, kind)
		assert_true(_popup.try_open(_world, canvas, Vector2(400, 300), Vector2(1600, 900)))
		assert_eq(_popup.kind, kind)
	var far := BattleSpace.PROJECTION * Vector2(_world.bounds.end.x - 40.0, 300.0)
	assert_true(BuildingPopup.building_at(_world, far) == null, "the open field is no building")
	_popup.free()


func test_existing_house_selects_its_own_popup_without_an_upgrade() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(_db, _db.story.start)
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var found := false
	for building in world.siege.works.buildings:
		if building.kind != CourtResidences.KIND:
			continue
		var canvas := BattleSpace.PROJECTION * building.point
		assert_eq(BuildingPopup.building_at(world, canvas), building)
		assert_true(_popup.try_open(world, canvas, Vector2(400, 300), Vector2(1600, 900)))
		_popup.refresh(state, world)
		assert_eq(_popup.kind, CourtResidences.KIND)
		assert_false(_popup._buttons["house_up"].visible)
		assert_true(_popup._state.text.contains("%d/%d" % [building.hp, building.max_hp]))
		found = true
		break
	assert_true(found, "a real residence exists")
	_popup.free()


func test_the_infirmary_lists_the_wounded_and_returns_them_for_gold() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	var row: Dictionary = _state.roster[0]
	var fit := DataConvert.to_int(row["fit"])
	row["fit"] = fit - 2
	row["wounded"] = [_state.day + 1, _state.day + 2]
	_popup.open("infirmary", Vector2.ZERO, Vector2(1600, 900))
	_popup.refresh(_state, _world)
	var menu := _popup._clinic
	assert_eq(menu._rows.size(), 1)
	assert_eq(menu._rows[0].due.text.split("\n").size(), 2, "both return days are shown")
	var gold := _state.gold
	menu._rows[0].one.pressed.emit()
	flow.process(_world, null)
	assert_eq(row["fit"], fit - 1)
	assert_true(_state.gold < gold)
	_popup.refresh(_state, _world)
	assert_false(menu._rows[0].all.visible, "one man left")
	menu._rows[0].one.pressed.emit()
	flow.process(_world, null)
	_popup.refresh(_state, _world)
	assert_eq(row["fit"], fit)
	assert_true(menu._empty.visible)
	_popup.free()


func test_equipment_market_opens_a_separate_window_and_pays_through_campaign_flow() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(900, 650)
	tree.root.add_child(viewport)
	viewport.add_child(_popup)
	_popup.open("market", Vector2(100, 80), Vector2(900, 650))
	_popup.refresh(_state, _world)
	assert_true(_popup._equipment_button.visible)
	_popup._equipment_button.pressed.emit()
	var menu := _popup._equipment_window
	assert_true(menu.visible)
	var cards: Array[Button] = menu._orders.duplicate()
	assert_eq(cards.size(), 2)
	if not cards.is_empty():
		var expected: Dictionary = _state.captains.equipment.offers(_state, _db)[0]
		var kind: StringName = expected["kind"]
		var price: int = _db.captain_equipment.by_id[kind].price
		var gold := _state.gold
		cards[0].pressed.emit()
		assert_true(flow.process(_world, null))
		_popup.refresh(_state, _world)
		assert_eq(_state.gold, gold - price)
		assert_eq(_state.captains.equipment.items[1].kind, kind)
		assert_true(menu._status.text.contains(_db.captain_equipment.by_id[kind].title))
	viewport.free()


func test_a_stale_equipment_button_does_not_dispatch_after_the_window_closes() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(900, 650)
	tree.root.add_child(viewport)
	viewport.add_child(_popup)
	_popup.open("market", Vector2(100, 80), Vector2(900, 650))
	_popup.refresh(_state, _world)
	_popup._equipment_button.pressed.emit()
	var menu := _popup._equipment_window
	var former: Button
	if not menu._orders.is_empty():
		former = menu._orders[0]
	assert_true(former != null)
	if former != null:
		menu.observe(null, null)
		former.pressed.emit()
		menu.observe(_state, _db)
		menu.open_section(CaptainEquipmentWindow.Section.MARKET)
		former.pressed.emit()
	assert_empty(_asked, "closed and superseded window controls cannot queue an order")
	viewport.free()


func test_delayed_forge_click_does_not_spend_a_new_mornings_resources() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	assert_eq(_state.build(_db, "smithy"), "")
	assert_eq(_state.build(_db, "smithy"), "")
	assert_eq(CampaignSmithy.buys_metal(_state), "")
	_state.phase = CampaignState.Phase.NIGHT
	flow.receive("captain_equipment_craft", "")
	assert_true(_state.advance())
	var gold := _state.gold
	var metal := _state.metal
	assert_false(flow.process(_world, null))
	assert_eq(flow.notice, "Preparations changed. Choose the workshop action again.")
	assert_eq(_state.gold, gold)
	assert_eq(_state.metal, metal)
	assert_eq(_state.captains.equipment.attempts_used(_state), 0)
	var previous_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_eq(_popup.tr(PlayerCaptainEquipment.FORGE_TIRED), "Кузнец устал. Возвращайтесь завтра")
	TranslationServer.set_locale(previous_locale)
	_popup.free()


func test_the_quarry_takes_up_to_six_workers_from_the_townsfolk() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	_popup.open("quarry", Vector2.ZERO, Vector2(1600, 900))
	var more := _button("crew_more")
	for i in 8:
		_popup.refresh(_state, _world)
		if not more.disabled:
			more.pressed.emit()
			flow.process(_world, null)
	assert_eq(_state.quarry_crew, mini(6, _db.rules.settlement.house_first_reserve))
	assert_eq(Settlement.quarry_workers(_state), _state.quarry_crew, "every worker mends")
	_popup.refresh(_state, _world)
	assert_true(more.disabled, "full or no townsfolk left")
	_button("crew_less").pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["crew", "-1"]))
	_popup.free()


func test_quarry_mouse_release_survives_a_ui_refresh() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(900, 650)
	tree.root.add_child(viewport)
	viewport.add_child(_popup)
	_popup.open("quarry", Vector2(120, 140), viewport.size)
	_popup.refresh(_state, _world)
	await frames(3)
	var center := _button("crew_more").get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = center
	viewport.push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = center
	click.pressed = true
	viewport.push_input(click, true)
	_popup.refresh(_state, _world)
	await frames(1)
	var release := click.duplicate() as InputEventMouseButton
	release.pressed = false
	viewport.push_input(release, true)
	flow.process(_world, null)
	assert_eq(_state.quarry_crew, 1, "the mouse click hires one worker across a refresh")
	viewport.free()


func test_market_and_barracks_offer_their_actions() -> void:
	_popup.open("market", Vector2.ZERO, Vector2(1600, 900))
	_popup.refresh(_state, _world)
	assert_true(_button("powder").visible and not _button("powder").disabled)
	assert_true(_button("crystals").visible)
	_button("crystals").pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["stock", "mana"]))
	assert_false(_button("crew_more").visible, "no quarry buttons at the market")
	var pages: Array[StringName] = []
	_popup.page_requested.connect(func(id: StringName) -> void: pages.append(id))
	_popup.open("barracks", Vector2.ZERO, Vector2(1600, 900))
	_popup.refresh(_state, _world)
	_button("army").pressed.emit()
	assert_eq(pages, [&"army"] as Array[StringName])
	_state.phase = CampaignState.Phase.ASSAULT
	_popup.refresh(_state, _world)
	assert_true(_button("army").disabled, "orders wait for the morning")
	_popup.refresh(null, _world)
	assert_false(_popup.visible, "no campaign, no popup")
	_popup.free()


func test_every_text_is_russian() -> void:
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	tree.root.add_child(_popup)
	var checker := TRANSLATIONS.new()
	var found: Dictionary[String, bool] = {}
	for kind: String in BuildingPopup.KINDS:
		_popup.open(kind, Vector2.ZERO, Vector2(1600, 900))
		_popup.refresh(_state, _world)
		checker._collect(_popup, found)
	TranslationServer.set_locale(locale)
	_popup.queue_free()
	assert_true(found.is_empty(), "untranslated: %s" % [found.keys()])


func _building(kind: String) -> SiegeBuilding:
	for building in _world.siege.works.buildings:
		if building.kind == kind:
			return building
	return null


func _button(key: String) -> Button:
	return _popup._buttons[key]


func test_a_neighbour_never_resizes_a_building_and_placement_keeps_room() -> void:
	# A playtest: the market shrank when the barracks went up beside it.
	var market := _building("market")
	var barracks := _building("barracks")
	var center := market.point
	var ranks := {"market": 2}
	var siege := _world.siege
	siege.works.buildings.assign([market])
	var alone := _plot_for(CitadelBuildings.fit_plots(siege, ranks), market)
	var room := Vector2(
		siege.catalog.number("building_room_x"), siege.catalog.number("building_room_y")
	)
	for step: Vector2 in [
		Vector2(-SiegeBuilding.SIZE.x - room.x, 0.0), Vector2(0.0, SiegeBuilding.SIZE.y + room.y)
	]:
		var nearer := step - step.normalized() * 2.0
		assert_eq(
			CampaignBuildings.blocker(siege, center + nearer),
			"Too close to another work.",
			"a house can't be squeezed against its neighbour"
		)
		assert_eq(CampaignBuildings.blocker(siege, center + step), "", "at full room it fits")
		barracks.point = center + step
		siege.works.buildings.append(barracks)
		var plots := CitadelBuildings.fit_plots(siege, ranks)
		var market_plot := _plot_for(plots, market)
		var barracks_plot := _plot_for(plots, barracks)
		assert_eq(market_plot.texture, CitadelBuildings.MARKET_UPGRADED)
		assert_eq(market_plot.body(), alone.body(), "the market keeps its size beside the barracks")
		if step.y == 0.0:
			assert_false(
				market_plot.body().intersects(barracks_plot.body()),
				"side by side at the allowed room the pictures don't overlap"
			)
		assert_eq(market.point, center)
		assert_eq(BuildingPopup.building_at(_world, market_plot.body().get_center(), plots), market)
		assert_eq(
			BuildingPopup.building_at(_world, barracks_plot.body().get_center(), plots), barracks
		)
		siege.works.buildings.erase(barracks)
	siege.works.buildings.append(barracks)
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	layer.render(_world, Rect2(), Vector2i.ZERO, {"market": 2})
	market.hp = 0
	_world.tick += 1
	layer.render(_world, Rect2(), Vector2i.ZERO, {"market": 2})
	assert_true(
		BuildingPopup.building_at(_world, alone.foot, layer.plots) != market,
		"a destroyed market cannot take clicks"
	)
	assert_eq(CampaignBuildings.blocker(siege, center), "", "a ruin frees its construction site")
	assert_eq(
		_plot_for(CitadelBuildings.fit_plots(siege, ranks), market),
		null,
		"the town's life leaves the destroyed market"
	)
	var remaining := _plot_for(layer.plots, barracks)
	assert_eq(
		BuildingPopup.building_at(_world, remaining.body().get_center(), layer.plots), barracks
	)
	barracks.hp = 0
	_world.tick += 1
	layer.render(_world, Rect2(), Vector2i.ZERO, {"market": 2})
	var ruin := _plot_for(layer.plots, barracks)
	assert_true(ruin != null, "retained art still has the fallen barracks' plot")
	if ruin != null:
		assert_eq(ruin.foot, remaining.foot, "the ruin stays on the original foundation")
		assert_true(
			CitadelBuildings.damage_picture(ruin.texture, StructureDamageArt.Stage.RUIN) != null,
			"the fallen barracks has an authored ruin sprite"
		)
		assert_eq(
			BuildingPopup.building_at(_world, ruin.foot, layer.plots),
			null,
			"the ruin has no building popup"
		)
	layer.free()
	_popup.free()


func test_default_plots_never_stand_on_a_neighbour() -> void:
	# A small courtyard clamps the town row onto the townsfolk's: the cathedral was drawn
	# over the house, the armory over the quarry.
	_state.earn("assault", 90000)
	for kind: String in [
		"guild", "smithy", "infirmary", "school", "war_school", "cathedral", "armory"
	]:
		assert_eq(_state.build(_db, kind), "", kind)
	assert_eq(_state.build(_db, "mercenary_camp"), "")
	assert_eq(_state.build(_db, "barracks"), "", "a second barracks")
	_world = BattleSetup.from_replay(_db, CampaignBattle.scenario(_state, _db))
	var siege := _world.siege
	var room_x := siege.catalog.number("building_room_x")
	var room_y := siege.catalog.number("building_room_y")
	var court := siege.fortress.courtyard_bounds()
	var buildings := siege.works.buildings
	for i in buildings.size():
		var area := SiegeBuilding.footprint(buildings[i].point)
		assert_true(court.encloses(area), "%s stands in the courtyard" % buildings[i].kind)
		for j in range(i + 1, buildings.size()):
			var other := SiegeBuilding.footprint(buildings[j].point)
			assert_false(
				area.grow_individual(room_x, room_y, room_x, room_y).intersects(other),
				"%s and %s keep their room" % [buildings[i].kind, buildings[j].kind]
			)
	_popup.free()


func _plot_for(
	plots: Array[CitadelBuildings.Plot], building: SiegeBuilding
) -> CitadelBuildings.Plot:
	for plot in plots:
		if plot.building == building:
			return plot
	return null


func test_market_rank_controls_the_grid_and_uses_authored_art() -> void:
	_popup.open("market", Vector2(450, 300), Vector2(1280, 720))
	_popup.refresh(_state, _world)
	assert_eq(_popup._market_art.texture, CitadelBuildings.BUILDINGS["market"])
	assert_eq(
		_popup._market_cards.filter(func(card: PanelContainer) -> bool: return card.visible).size(),
		7
	)
	assert_false(_popup._market_captions[0].text.is_empty())
	var first := _state.stall[0]
	assert_true(_popup._market_captions[3].text.begins_with(StallText.title(first)))
	_popup._market_offers[0].pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["stall", TownLife.offer_key(first)]))
	assert_eq(_state.build(_db, "market"), "")
	_popup.refresh(_state, _world)
	assert_eq(_popup._market_art.texture, CitadelBuildings.MARKET_UPGRADED)
	assert_eq(
		_popup._market_cards.filter(func(card: PanelContainer) -> bool: return card.visible).size(),
		9
	)
	_state.stall.clear()
	_popup.refresh(_state, _world)
	assert_true(_popup._market_offers[3].disabled, "out of stock stays visible")
	_popup.free()


func test_market_fits_when_opened_by_the_bottom_edge() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	tree.root.add_child(viewport)
	viewport.add_child(_popup)
	_popup.open("market", Vector2(1230, 690), viewport.size)
	_popup.refresh(_state, _world)
	await frames(6)
	var bounds := _popup.get_rect()
	assert_true(bounds.end.x <= viewport.size.x and bounds.end.y <= viewport.size.y)
	assert_true(bounds.size.y < 620.0, "the four-card menu stays compact after wrap")
	viewport.queue_free()


func test_market_preorder_uses_the_selected_category() -> void:
	_popup.open("market", Vector2(450, 300), Vector2(1280, 720))
	_popup.refresh(_state, _world)
	_popup._reserve_choice.select(3)
	_popup._reserve_submit.pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["market_preorder", "book"]))
	assert_eq(TownLife.reserve_stall(_state, "book"), "")
	_popup.refresh(_state, _world)
	assert_true(_popup._reserve_submit.disabled)
	_popup.free()


func test_the_house_explains_the_next_house_and_places_it_on_the_field() -> void:
	_popup.open("house", Vector2(400, 300), Vector2(1600, 900))
	_popup.refresh(_state, _world)
	assert_true(
		_popup._note.text.contains(tr("Next house: %d townsfolk, squads up to tier %d.") % [20, 3])
	)
	var placed: Array[StringName] = []
	_popup.place_requested.connect(
		func(_operation: SiegeCommand.Action, profile: StringName) -> void: placed.append(profile)
	)
	var asked := _asked.size()
	_button("house_up").pressed.emit()
	assert_eq(placed, [&"house"] as Array[StringName], "a new house is placed by the player")
	assert_eq(_asked.size(), asked, "not raised in place")
	assert_eq(_state.build(_db, "house"), "")
	assert_eq(Settlement.reserve_cap(_state), 20)
	assert_eq(Settlement.refill_tier(Settlement.house_level(_state)), 3)
	_popup.free()


func test_tiltyard_shows_unlock_reason_and_enqueues_exact_promotion() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = _state
	_popup.requested.connect(flow.receive)
	_popup.open("tiltyard", Vector2.ZERO, Vector2(1600, 900))
	var squad_id := 0
	for row in _state.roster:
		if str(row["kind"]) == "swordsman":
			squad_id = DataConvert.to_int(row["id"])
			break
	var action := "%d rondashier" % squad_id
	_state.buildings.erase("barracks")
	_popup.refresh(_state, _world)
	var menu := _popup._tilt
	UiTiles.picker_select(menu._options, action)
	menu._options.item_selected.emit(menu._options.selected)
	assert_true(menu._submit.disabled)
	assert_eq(menu._reason.text, tr("Tier 3 squads need barracks."))
	assert_eq(_state.build(_db, "barracks"), "")
	_popup.refresh(_state, _world)
	assert_false(menu._submit.disabled)
	var gold := _state.gold
	menu._submit.pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["promote", action]))
	assert_true(flow.process(_world, null))
	assert_eq(_state.gold, gold - 100)
	_popup.free()


func test_school_opens_four_research_stages_and_requests_the_exact_next_one() -> void:
	assert_eq(_state.build(_db, "school"), "")
	_popup.open("school", Vector2(400, 300), Vector2(1600, 900))
	_popup.refresh(_state, _world)
	var panel := _popup._school_panel
	assert_true(panel.visible)
	assert_eq(panel._rows.size(), 4)
	assert_false(panel._buy.disabled)
	panel._buy.pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["school_research", "1"]))
	assert_eq(BowSchool.upgrade(_state, 1), "")
	_popup.refresh(_state, _world)
	panel._buy.pressed.emit()
	assert_eq(_asked.back(), PackedStringArray(["school_research", "2"]))
	_popup.free()


func test_school_stage_reports_lock_when_the_purchase_is_unavailable() -> void:
	assert_eq(_state.build(_db, "school"), "")
	_state.pay("build", _state.gold)
	_popup.open("school", Vector2(400, 300), Vector2(1600, 900))
	_popup.refresh(_state, _world)
	var panel := _popup._school_panel
	assert_true(panel._buy.disabled)
	assert_true(panel._rows[0].text.contains(tr("Locked")))
	assert_eq(panel._reason.text, tr("Not enough gold."))
	panel._buy.pressed.emit()
	assert_empty(_asked)
	_popup.free()
