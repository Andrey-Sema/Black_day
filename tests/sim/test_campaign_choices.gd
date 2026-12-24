extends TestCase
## Retained morning choices must match a newly mounted page and never dispatch twice.

var db: GameDB
var state: CampaignState
var panel: CampaignPanel


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)
	state = CampaignState.start(db, 7, 1, 0)
	state.earn("assault", 8000)
	panel = CampaignPanel.new()
	tree.root.add_child(panel)
	panel.bind(db, state)


func _find(buttons: Array[Button], field: String, id: String) -> Button:
	for button in buttons:
		if str(button.get_meta(field)) == id:
			return button
	fail("No tile for " + id)
	return null


func _flow() -> CampaignFlow:
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	panel.requested.connect(flow.receive)
	return flow


func _describe(buttons: Array[Button]) -> Array:
	var result := []
	for b in buttons:
		(
			result
			. append(
				[
					b.get_meta("unit", ""),
					b.get_meta("building", ""),
					b.get_meta("price"),
					b.text,
					b.get_index(),
					b.disabled,
					b.tooltip_text,
					b.get_theme_font_size(&"font_size"),
					b.custom_minimum_size,
					b.focus_mode,
					b.icon,
				]
			)
		)
	return result


func _compare_fresh() -> void:
	var fresh := CampaignPanel.new()
	tree.root.add_child(fresh)
	fresh.bind(db, state)
	assert_eq(_describe(panel._hire_buttons), _describe(fresh._hire_buttons))
	assert_eq(_describe(panel._building_tiles), _describe(fresh._building_tiles))
	assert_eq(_describe(panel._stall_tiles), _describe(fresh._stall_tiles))
	fresh.free()


func test_discounted_hire_reuses_the_tile_and_queues_one_payment() -> void:
	var archer := _find(panel._hire_buttons, "unit", "archer")
	var full := DataConvert.to_int(archer.get_meta("price"))
	panel.show_class(&"ranged")
	archer.mouse_entered.emit()
	var flow := _flow()
	state.buildings["school"] = true
	state.bow_school_stage = 2
	var price := state.hire_price(db.get_unit(&"archer"))
	assert_true(price < full)
	for i in 4:
		panel.bind(db, state)
	assert_eq(_find(panel._hire_buttons, "unit", "archer"), archer)
	assert_eq(archer.get_meta("price"), price)
	assert_true(panel._card._price.text.contains(str(price)))
	assert_eq(panel._described_hire, archer)
	assert_eq(panel.action_buttons["hire"], panel._hire_buttons.front())
	_compare_fresh()
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var balance := state.gold
	var entries := state.ledger.entries.size()
	var roster := state.roster.size()
	archer.pressed.emit()
	assert_eq(flow.requests.size(), 1)
	assert_true(flow.process(world, null))
	assert_eq(state.roster.size(), roster + 1)
	assert_eq(state.gold, balance - price)
	assert_eq(state.ledger.entries.size(), entries + 1)
	assert_empty(state.audit())
	panel.free()


func test_upgrade_after_placement_uses_live_price_and_preserves_card() -> void:
	var market := _find(panel._building_tiles, "building", "market")
	var flow := _flow()
	var placed := []
	panel.place_requested.connect(
		func(action: int, kind: StringName) -> void: placed.append([action, kind])
	)
	market.pressed.emit()
	assert_eq(placed, [[SiegeCommand.Action.BUILD_BUILDING, &"market"]])
	assert_eq(state.build(db, "market"), "")
	market.mouse_entered.emit()
	state.vouchers["market"] = 30
	var quote := state.building_price("market")
	panel.bind(db, state)
	assert_eq(_find(panel._building_tiles, "building", "market"), market)
	assert_eq(market.get_meta("price"), quote)
	assert_eq(panel._described_keep, market)
	assert_true(panel._keep_card._price.text.contains(str(quote)))
	_compare_fresh()
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var gold := state.gold
	market.pressed.emit()
	assert_eq(placed.size(), 1)
	assert_eq(flow.requests.size(), 1)
	assert_true(flow.process(world, null))
	assert_eq(state.gold, gold - quote)
	assert_false(state.vouchers.has("market"))
	assert_eq(state.building_count("market"), 2)
	assert_empty(state.audit())
	panel.bind(db, state)
	_compare_fresh()
	panel.free()


func test_changed_locks_and_touch_use_current_quote_without_dispatch() -> void:
	var flow := _flow()
	var archer := _find(panel._hire_buttons, "unit", "archer")
	state.pay("hire", state.gold)
	panel.bind(db, state)
	assert_true(archer.disabled)
	var tap := InputEventScreenTouch.new()
	tap.pressed = true
	archer.gui_input.emit(tap)
	assert_eq(panel._described_hire, archer)
	assert_true(panel._card._blocker.visible)
	assert_true(archer.tooltip_text.contains(str(archer.get_meta("price"))))
	archer.pressed.emit()
	assert_true(flow.requests.is_empty())
	state.earn("raid", 1000)
	panel.bind(db, state)
	assert_false(archer.disabled)
	assert_false(panel._card._blocker.visible)
	_compare_fresh()
	panel.free()


func test_rotated_market_never_buys_the_new_lot_for_a_retired_button() -> void:
	assert_eq(state.build(db, "market"), "")
	panel.bind(db, state)
	var flow := _flow()
	var old := panel._stall_tiles[0]
	var original := TownLife.offer_key(state.stall[0])
	state.stall.reverse()
	panel.bind(db, state)
	old.pressed.emit()
	assert_true(flow.requests.is_empty())
	var current := panel._stall_tiles[0]
	assert_eq(current.get_meta("offer"), 0)
	var key := TownLife.offer_key(state.stall[0])
	assert_true(key != original)
	current.mouse_entered.emit()
	assert_true(panel._keep_card._price.text.contains(str(TownLife.offer_price(state.stall[0]))))
	current.pressed.emit()
	assert_eq(flow.requests.size(), 1)
	assert_eq(flow.requests[0][1], key)
	state.stall.clear()
	panel.bind(db, state)
	assert_false(panel.action_buttons.has("stall"))
	assert_true(panel._stall_tiles.is_empty())
	panel.free()


func test_restore_new_scene_database_mode_and_locale_invalidate_old_choices() -> void:
	var flow := _flow()
	var old := panel._hire_buttons[0]
	state = CampaignState.start(db, 11, 1, 0)
	panel.bind(db, state)
	old.pressed.emit()
	assert_true(flow.requests.is_empty())
	assert_true(old.is_queued_for_deletion())
	old = panel._hire_buttons[0]
	state.story_id = "raven_keep"
	panel.bind(db, state)
	assert_true(old.is_queued_for_deletion())
	old = panel._hire_buttons[0]
	db = GameDB.load_default(SimWorld.TICK_RATE)
	panel.bind(db, state)
	assert_true(old.is_queued_for_deletion())
	state.story_assault = true
	panel.bind(db, state)
	assert_true(panel._building_tiles.is_empty())
	assert_false(panel.action_buttons.has("build"))
	for button in panel._hire_buttons:
		assert_true(StoryAssault.eligible(db.get_unit(StringName(str(button.get_meta("unit"))))))
	state.story_assault = false
	panel.bind(db, state)
	assert_false(panel._building_tiles.is_empty())
	var previous := TranslationServer.get_locale()
	old = panel._hire_buttons[0]
	TranslationServer.set_locale("en" if previous.begins_with("ru") else "ru")
	panel.bind(db, state)
	assert_true(old.is_queued_for_deletion())
	_compare_fresh()
	TranslationServer.set_locale(previous)
	panel.free()


func test_focus_and_roster_selection_survive_rebinding() -> void:
	tree.root.add_child(panel.army_page)
	panel.show_class(&"ranged")
	var archer := _find(panel._hire_buttons, "unit", "archer")
	archer.focus_mode = Control.FOCUS_ALL
	archer.grab_focus()
	assert_true(archer.has_focus())
	panel._roster.select(panel._roster.item_count - 1)
	var selected := UiTiles.picker_value(panel._roster)
	state.buildings["school"] = true
	state.bow_school_stage = 2
	panel.bind(db, state)
	assert_true(archer.has_focus())
	assert_eq(UiTiles.picker_value(panel._roster), selected)
	assert_true(panel._class_pages[&"ranged"].visible)
	panel.army_page.free()
	panel.free()


func test_sanctuary_tiles_buy_and_select_their_distinct_sprites() -> void:
	var flow := _flow()
	var placement := BuildPlacement.new()
	panel.place_requested.connect(placement.arm)
	for kind: String in ["chapel", "cathedral"]:
		panel.bind(db, state)
		var choice := _find(panel._building_tiles, "building", kind)
		if choice == null:
			break
		var price := 150 if kind == "chapel" else 375
		assert_eq(choice.get_meta("price"), price)
		assert_true(choice.icon != null)
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var point := CampaignBuildings.default_site(w.siege, kind, 0)
		var before := state.gold
		choice.pressed.emit()
		assert_eq(placement.profile, StringName(kind))
		assert_true(flow.fortify(w, placement.command(w, BattleSpace.project(point))))
		assert_eq(before - state.gold, price)
		var built := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var hit := BuildingPopup.building_at(built, BattleSpace.project(point))
		assert_true(hit != null and hit.kind == kind)
		var plots := CitadelBuildings.fit_plots(built.siege)
		for plot: CitadelBuildings.Plot in plots:
			if plot.building != hit:
				continue
			assert_eq(plot.width, 90.0 if kind == "chapel" else 165.0)
			assert_eq(plot.texture.get_width(), 496 if kind == "chapel" else 864)
			assert_eq(plot.foot, BattleSpace.project(hit.point))
			assert_eq(BuildingPopup.building_at(built, plot.body().get_center(), plots), hit)
	panel.free()


## Playtest 24.12.2026: after a click on "Fortify as before" the card jumped to the first
## building, a castle already upgraded to the full, and its refusal read as the button's.
func test_the_keep_card_stays_on_a_fixed_tile_after_a_refresh() -> void:
	var tile := panel._fixed_tiles[CampaignPanel.FIX_FORTIFY]
	tile.mouse_entered.emit()
	panel.bind(db, state)
	assert_eq(panel._described_keep, tile)
	panel.free()
