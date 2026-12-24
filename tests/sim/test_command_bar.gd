extends TestCase
## The bottom command bar: tabs, the siege pages (section and engine pickers, one button per
## tower and trap kind) and the campaign pages (one hire button per unit, sorted by price).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_tabs_switch_pages_and_hidden_tabs_fall_back_to_orders() -> void:
	var bar := CommandBar.new()
	tree.root.add_child(bar)
	var orders := Label.new()
	var towers := Label.new()
	bar.add_page(CommandBar.ORDERS, "Orders", "", orders)
	bar.add_page(&"towers", "Towers", "", towers)
	assert_eq(bar.current, CommandBar.ORDERS, "the first page opens first")
	bar.show_page(&"towers")
	assert_eq(bar.current, &"towers")
	assert_true(towers.is_visible_in_tree() and not orders.is_visible_in_tree())
	bar.set_available(&"towers", false)
	assert_eq(bar.current, CommandBar.ORDERS, "a hidden page falls back to the orders")
	assert_false(bar.has_tab(&"towers"))
	bar.show_page(&"towers")
	assert_eq(bar.current, CommandBar.ORDERS, "a hidden tab cannot be opened")
	assert_eq(bar.page_ids().size(), 2)
	bar.free()


func test_tower_and_trap_pages_always_arm_free_placement() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(2, 1, 0))
	panel.bind_scenario(world.siege)
	var orders: Array = []
	panel.place_requested.connect(
		func(operation: int, profile: StringName) -> void: orders.append([operation, profile])
	)
	var empty: Array[SimSquad] = []
	var free_section := -1
	for section in world.siege.fortress.segments:
		if world.siege.tower_on(section.index) == null and section.hp > 0:
			free_section = section.index
	assert_true(free_section >= 0, "some section has no tower")
	panel._choose_section(free_section)
	panel.update_scenario(world, empty)
	assert_true(world.siege.catalog.towers.has(&"frost"), "the old tower ID still resolves")
	assert_false(panel._tower_buttons.has(&"frost"), "the retired tower is not offered")
	var buildable := 0
	for profile: StringName in world.siege.catalog.towers:
		if not world.siege.catalog.can_build_tower(profile):
			assert_false(panel._tower_buttons.has(profile), String(profile))
			continue
		buildable += 1
		assert_true(panel._tower_buttons.has(profile), String(profile))
		var card := panel._tower_buttons[profile]
		assert_true(card.icon != null, String(profile))
		assert_eq(card.icon, UiIcons.tower(profile), String(profile))
	assert_eq(panel._tower_buttons.size(), buildable)
	for profile: StringName in FortressArtillery.PROFILES:
		assert_eq(
			panel._tower_buttons[profile].icon, FortressArtillery.icon(profile), String(profile)
		)
	assert_eq(panel._trap_buttons.size(), world.siege.catalog.traps.size())
	var cannon := panel._tower_buttons[&"cannon"]
	assert_false(cannon.disabled, "a free section takes a tower")
	assert_false(cannon.tooltip_text.is_empty())
	cannon.pressed.emit()
	assert_eq(orders.back(), [SiegeCommand.Action.BUILD_TOWER, &"cannon"])
	var built := (world.siege.towers.values()[0] as SiegeTower).section
	panel._choose_section(built)
	panel.update_scenario(world, empty)
	assert_false(cannon.disabled, "the selected wall section does not restrict placement")
	panel._trap_buttons[&"stakes"].pressed.emit()
	assert_eq(orders.back(), [SiegeCommand.Action.BUILD_TRAP, &"stakes"])
	assert_true(panel._section_buttons[built].button_pressed, "the picked section is marked")
	panel.free()


func test_gate_tab_lists_one_ordinary_gate_without_wall_actions() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var world := SimWorld.new(db, 2, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	assert_true(wall.ring == null)
	panel.bind_scenario(world.siege)
	panel.update_scenario(world, [])
	assert_eq(panel._gates._buttons.keys(), [wall.gate_index])
	assert_eq(panel.walls_page.get_child_count(), 3, "gate picker, commands and status only")
	assert_eq(panel.walls_page.get_child(0), panel._gates)
	assert_eq(panel.walls_page.get_child(1).get_child_count(), 3, "door, grate and repair")
	assert_eq(panel.walls_page.get_child(2), panel._gate_info)
	assert_true(panel._gate_repair.disabled, "an intact gate does not need repair")
	var gate := wall.segments[wall.gate_index]
	panel.order_requested.connect(
		func(action: SiegeCommand.Action, target: int, _profile: StringName, _site: int) -> void:
			assert_eq(target, gate.index)
			world.siege.set_gate(world, action, target)
	)
	var door := panel._buttons[SiegeCommand.Action.OPEN_GATE]
	door.pressed.emit()
	assert_true(gate.passable())
	panel.update_scenario(world, [])
	door.pressed.emit()
	assert_false(gate.passable())
	var builds: Array = []
	panel.place_requested.connect(
		func(action: SiegeCommand.Action, profile: StringName) -> void:
			builds.append([action, profile])
	)
	var column := panel._tower_row.get_parent()
	var field := column.get_child(column.get_child_count() - 1)
	(field.get_child(0) as Button).pressed.emit()
	assert_eq(builds, [[SiegeCommand.Action.BUILD_WALL, SiegeCommand.WALL_ALONG]])
	panel.free()


func test_grate_control_lowers_and_raises_the_visible_barrier() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(2, 1, 0))
	var siege := world.siege
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	panel.bind_scenario(siege)
	panel.order_requested.connect(
		func(operation: int, target: int, profile: StringName, _site: int) -> void:
			var order := SiegeCommand.create(
				world.tick + 1, operation as SiegeCommand.Action, target, [], profile
			)
			assert_true(world.queue_command(order))
	)
	var squads: Array[SimSquad] = []
	siege.set_gate(world, SiegeCommand.Action.OPEN_GATE)
	panel.update_scenario(world, squads)
	var grate: Button = panel._buttons[SiegeCommand.Action.LOWER_GRATE]
	assert_true(grate.visible and not grate.disabled)
	assert_eq(grate.text, "Lower grate")
	grate.pressed.emit()
	world.step()
	assert_false(gate.passable())
	assert_eq(MarchFortress.gate_cell(gate), 2)
	panel.update_scenario(world, squads)
	assert_eq(grate.text, "Raise grate")
	grate.pressed.emit()
	world.step()
	assert_true(gate.passable())
	assert_eq(MarchFortress.gate_cell(gate), 0)
	panel.free()


func test_army_page_hires_each_unit_by_its_own_button_cheapest_first() -> void:
	var panel := CampaignPanel.new()
	tree.root.add_child(panel)
	var state := CampaignState.start(db, 7, 1, 0)
	state.open_balance("test", 10000)
	panel.bind(db, state)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	panel.update_state(state, world, "")
	var requests: Array = []
	panel.requested.connect(
		func(action: String, argument: String) -> void: requests.append([action, argument])
	)
	assert_true(panel._hire_buttons.size() > 20)
	for kind: StringName in UiTiles.TROOP_CLASSES:
		var last_price := 0
		var tiles := panel._class_pages[kind].get_children()
		assert_false(tiles.is_empty(), "%s have their own tiles" % kind)
		for tile: Node in tiles:
			var button := tile as Button
			var price := DataConvert.to_int(button.get_meta("price"))
			assert_true(price >= last_price, "sorted by price: %s" % button.text)
			assert_true(button.text.contains(str(price)), "the tile shows its price")
			last_price = price
			var def := db.get_unit(StringName(str(button.get_meta("unit"))))
			var lock := CampaignEvents.hire_lock(state, def)
			assert_eq(button.disabled, not lock.is_empty(), "open in the morning unless locked")
	for button in panel._hire_buttons:
		var def := db.get_unit(StringName(str(button.get_meta("unit"))))
		assert_eq(button.get_parent(), panel._class_pages[UiTiles.troop_class(def)])
	panel.show_class(&"cavalry")
	assert_true(panel._class_pages[&"cavalry"].visible)
	assert_false(panel._class_pages[&"infantry"].visible, "one class at a time")
	var rider := panel._class_pages[&"cavalry"].get_child(0) as Button
	rider.mouse_entered.emit()
	assert_true(panel._card._title.text == rider.text.get_slice("\n", 0), "the card follows hover")
	assert_true(panel._card._grid.get_child_count() >= 16, "health, armour, damage, reach, crit...")
	panel._hire_buttons[0].pressed.emit()
	assert_eq(requests.back()[0], "hire")
	assert_true(db.units.has(StringName(str(requests.back()[1]))))
	state.phase = CampaignState.Phase.ASSAULT
	panel.update_state(state, world, "")
	assert_true(panel._hire_buttons[0].disabled, "no hiring during the assault")
	assert_true(panel._hire_buttons[0].tooltip_text.contains("\n"), "and the tooltip says why")
	assert_false(panel._building_tiles.is_empty(), "buildings have their tiles")
	var market := panel._building_tiles[0]
	market.mouse_entered.emit()
	assert_true(panel._keep_card._price.text.contains(str(market.get_meta("price"))))
	# A building nobody has built yet reads 0/N (0.18.0: it read 1/2, as if one stood already).
	for tile in panel._building_tiles:
		var kind := str(tile.get_meta("building"))
		var limit := state.building_limit(kind)
		if limit > 1:
			var count := "%d/%d" % [state.building_count(kind), limit]
			assert_true(tile.text.contains(count), "%s shows %s: %s" % [kind, count, tile.text])
	panel.free()


func test_locked_hire_and_building_cards_show_requirements_without_queuing_orders() -> void:
	var panel := CampaignPanel.new()
	tree.root.add_child(panel)
	var state := CampaignState.start(db, 7, 1, 0)
	state.open_balance("test", 10000)
	state.buildings.erase("barracks")
	state.buildings["house"] = 1
	state.buildings["tenement"] = 1
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	panel.bind(db, state)
	panel.update_state(state, world, "")
	tree.root.add_child(panel.army_page)
	panel.army_page.position = Vector2(0, 200)
	var requests: Array = []
	panel.requested.connect(
		func(action: String, argument: String) -> void: requests.append([action, argument])
	)
	panel.place_requested.connect(
		func(action: int, argument: StringName) -> void: requests.append([action, argument])
	)
	var recruit: Button
	for tile in panel._hire_buttons:
		var def := db.get_unit(StringName(str(tile.get_meta("unit"))))
		if def.tier == 3 and not def.has_tag(&"mercenary"):
			recruit = tile
			panel.show_class(UiTiles.troop_class(def))
			break
	assert_true(recruit != null)
	if recruit != null:
		assert_true(recruit.disabled)
		await frames(2)
		for down: bool in [true, false]:
			var tap := InputEventScreenTouch.new()
			tap.position = recruit.get_global_rect().get_center()
			tap.pressed = down
			tree.root.push_input(tap, true)
		assert_true(panel._card._blocker.text.contains("Tier 3 squads need barracks"))
		recruit.pressed.emit()
		state.buildings["barracks"] = 1
		panel.update_state(state, world, "")
		assert_false(recruit.disabled)
		assert_false(panel._card._blocker.visible)
	var income_house: Button
	for tile in panel._building_tiles:
		if str(tile.get_meta("building")) == "tenement":
			income_house = tile
	assert_true(income_house != null)
	if income_house != null:
		assert_true(income_house.disabled)
		income_house.mouse_entered.emit()
		assert_true(panel._keep_card._blocker.text.contains("build or upgrade a house"))
		income_house.pressed.emit()
	assert_true(requests.is_empty(), "inspecting a locked action does not queue an order")
	panel.army_page.free()
	panel.free()


func test_frame_limit_option_round_trips_and_clamps() -> void:
	var options := GameOptions.new()
	assert_eq(GameOptions.FRAME_LIMITS[options.frame_limit], 0, "follows the monitor by default")
	options.apply({"frame_limit": 2})
	assert_eq(options.snapshot()["frame_limit"], 2)
	options.apply({"frame_limit": 99})
	assert_eq(options.frame_limit, GameOptions.FRAME_LIMITS.size() - 1)
	options.apply({"frame_limit": "fast"})
	assert_eq(options.frame_limit, 0)
	options.apply_frame_limit()


func test_a_window_in_the_background_does_not_draw_at_full_speed() -> void:
	var options := GameOptions.new()
	for index in GameOptions.FRAME_LIMITS.size():
		options.apply({"frame_limit": index})
		assert_eq(options.frame_ceiling(false), maxi(0, GameOptions.FRAME_LIMITS[index]))
		assert_eq(options.frame_ceiling(true), GameOptions.BACKGROUND_FPS)


func test_android_frame_ceiling_is_independent_of_desktop() -> void:
	var options := GameOptions.new()
	assert_eq(GameOptions.ANDROID_FRAME_LIMITS[options.android_frame_limit], 0)
	assert_eq(GameOptions.ANDROID_FRAME_LIMITS, [0, 30, 60, 90])
	options.apply({"frame_limit": 5, "android_frame_limit": 2})
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_eq(copy.android_frame_limit, 2)
	assert_eq(GameOptions.ANDROID_FRAME_LIMITS[copy.android_frame_limit], 60)
	assert_eq(GameOptions.FRAME_LIMITS[copy.frame_limit], -1)
	copy.apply({"frame_limit": 2})
	assert_eq(copy.android_frame_limit, 0, "old files preserve Android's presentation policy")
	assert_eq(GameOptions.FRAME_LIMITS[copy.frame_limit], 120)
	copy.apply({"android_frame_limit": 999})
	assert_eq(copy.android_frame_limit, 3)
	copy.apply({"android_frame_limit": -1})
	assert_eq(copy.android_frame_limit, 0)


## The frames-per-second counter (0.18.0): off by default, kept in the options, coloured.
func test_the_fps_counter_is_an_option() -> void:
	var options := GameOptions.new()
	assert_false(options.show_fps, "off by default")
	options.apply({"show_fps": true})
	assert_eq(options.snapshot()["show_fps"], true)
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_true(copy.show_fps, "round trip")
	var label := FpsLabel.new()
	label.show_rate(24)
	assert_eq(label.text, "FPS 24")
	assert_eq(label.get_theme_color("font_color"), FpsLabel.SLOW)
	label.show_rate(60)
	assert_eq(label.get_theme_color("font_color"), FpsLabel.SMOOTH)
	label.free()


func test_volume_sliders_and_window_mode_round_trip_and_reach_the_buses() -> void:
	for bus: StringName in GameOptions.VOLUME_BUSES:
		assert_true(AudioServer.get_bus_index(bus) >= 0, "bus %s exists" % bus)
	var options := GameOptions.new()
	options.apply({"volumes": [50, 0, 140, "loud"], "window_mode": 1})
	assert_eq(
		options.volumes, [50, 0, 100, 90] as Array[int], "clamped, bad values keep the default"
	)
	assert_eq(options.window_mode, GameOptions.WindowMode.FULLSCREEN)
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_eq(copy.volumes, options.volumes)
	assert_eq(copy.window_mode, options.window_mode)
	options.apply({"window_mode": 9})
	assert_eq(options.window_mode, GameOptions.WindowMode.BORDERLESS)
	options.apply_audio()
	var music := AudioServer.get_bus_index(GameOptions.MUSIC_BUS)
	assert_true(AudioServer.is_bus_mute(music), "a slider at zero mutes its bus")
	var master := AudioServer.get_bus_index(&"Master")
	assert_near(AudioServer.get_bus_volume_db(master), linear_to_db(0.5), 0.01)
	options.apply_window()
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(options)
	popup._volumes[0].value = 20
	assert_near(AudioServer.get_bus_volume_db(master), linear_to_db(0.2), 0.01, "live")
	popup._cancel()
	assert_near(AudioServer.get_bus_volume_db(master), linear_to_db(0.5), 0.01, "restored")
	GameOptions.new().apply_audio()
	popup.free()


func test_a_campaign_difficulty_is_not_translated_as_a_unit_name() -> void:
	var previous := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	var popup := OptionsPopup.new()
	tree.root.add_child(popup)
	popup.build(GameOptions.new())
	var standard := popup._difficulty.get_item_text(1)
	assert_eq(popup.tr(standard), "Стандартная")
	assert_eq(popup.tr("Standard"), "Знаменосец", "the unit name keeps its own translation")
	popup.free()
	TranslationServer.set_locale(previous)


func test_tab_keys_cycle_through_visible_tabs() -> void:
	var bar := CommandBar.new()
	tree.root.add_child(bar)
	for id: StringName in [CommandBar.ORDERS, &"walls", &"towers"]:
		bar.add_page(id, String(id), "", Label.new())
	bar.set_available(&"walls", false)
	bar.cycle(1)
	assert_eq(bar.current, &"towers", "hidden tabs are skipped")
	bar.cycle(1)
	assert_eq(bar.current, CommandBar.ORDERS, "wraps around")
	bar.cycle(-1)
	assert_eq(bar.current, &"towers")
	assert_true(InputMap.has_action(&"tab_next") and InputMap.has_action(&"tab_previous"))
	bar.free()


func test_wall_popup_selects_defenders_and_keeps_construction_on_the_field() -> void:
	var siege_panel := SiegePanel.new()
	tree.root.add_child(siege_panel)
	var popup := WallPopup.new()
	popup.siege_panel = siege_panel
	tree.root.add_child(popup)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(2, 1, 0))
	siege_panel.bind_scenario(world.siege)
	var wall := world.siege.fortress
	var mounted := -1
	for squad in world.squads:
		if squad.team == 0 and squad.wall_section >= 0:
			mounted = squad.wall_section
	assert_true(mounted >= 0, "archers start on the wall")
	var top := BattleSpace.project(wall.center(wall.segments[mounted]), wall.height)
	assert_eq(WallPopup.section_at(world.siege, top), mounted, "a click on the wall walk")
	assert_eq(WallPopup.section_at(world.siege, top + Vector2(400, 0)), -1, "off the wall")
	var empty: Array[SimSquad] = []
	popup.open(mounted, Vector2(800, 400), Vector2(1600, 900))
	siege_panel.update_scenario(world, empty)
	popup.refresh(world)
	assert_true(popup.visible)
	assert_eq(siege_panel.selected_section(), mounted, "the panel follows the popup")
	assert_true(popup._squads.get_child_count() > 0, "the defenders on the section are listed")
	var picked: Array = []
	popup.squads_selected.connect(func(ids: PackedInt32Array) -> void: picked.append(ids))
	(popup._squads.get_child(0) as Button).pressed.emit()
	assert_false((picked[0] as PackedInt32Array).is_empty())
	var free_section := -1
	for section in wall.segments:
		if world.siege.tower_on(section.index) == null and section.hp > 0:
			free_section = section.index
	var orders: Array = []
	siege_panel.place_requested.connect(
		func(operation: int, profile: StringName) -> void: orders.append([operation, profile])
	)
	popup.open(free_section, Vector2(800, 400), Vector2(1600, 900))
	siege_panel.update_scenario(world, empty)
	popup.refresh(world)
	assert_false(popup._buttons[SiegeCommand.Action.UPGRADE_POWER].visible)
	siege_panel._tower_buttons[&"cannon"].pressed.emit()
	assert_eq(orders.back(), [SiegeCommand.Action.BUILD_TOWER, &"cannon"])
	popup.free()
	siege_panel.free()


func test_fortification_shows_the_price_and_checks_the_budget() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var popup := WallPopup.new()
	popup.siege_panel = panel
	tree.root.add_child(popup)
	var state := CampaignState.start(db, 72, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	panel.bind_scenario(world.siege)
	popup.open(2, Vector2(800, 400), Vector2(1600, 900))
	var empty: Array[SimSquad] = []
	panel.update_scenario(world, empty, true, 450)
	popup.refresh(world)
	assert_true(panel._tower_buttons[&"catapult"].disabled)
	assert_false(panel._tower_buttons[&"ballista"].disabled)
	assert_true(panel._tower_buttons[&"catapult"].text.contains("480"))
	panel._tower_buttons[&"catapult"].mouse_entered.emit()
	assert_true(panel._tower_card._price.text.contains("480"))
	assert_true(panel._tower_card._blocker.text.contains("30 more gold"))
	panel.update_scenario(world, empty, true, 480)
	popup.refresh(world)
	assert_false(panel._tower_buttons[&"catapult"].disabled)
	assert_false(panel._tower_card._blocker.visible)
	popup.free()
	panel.free()


func test_campaign_fortification_cards_explain_smithy_metal_and_powder() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var state := CampaignState.start(db, 72, 0, 0)
	state.open_balance("test", 10000)
	state.metal = 0
	state.powder = 0
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	panel.bind_scenario(world.siege)
	var empty: Array[SimSquad] = []
	panel.update_scenario(world, empty, true, state.gold, state)
	var cannon := panel._tower_buttons[&"cannon"]
	cannon.mouse_entered.emit()
	assert_true(cannon.disabled)
	assert_true(panel._tower_card._blocker.text.contains("smithy with workers and a market"))
	var arrow := panel._tower_buttons[&"arrow"]
	arrow.mouse_entered.emit()
	assert_true(arrow.disabled)
	assert_true(panel._tower_card._blocker.text.contains("more metal"))
	var mine := panel._trap_buttons[&"mine"]
	mine.mouse_entered.emit()
	assert_true(mine.disabled)
	assert_true(panel._trap_card._blocker.text.contains("powder to detonate a mine"))
	state.metal = state.town_rules.tower_metal
	state.powder = state.economy.powder_per_mine
	panel.update_scenario(world, empty, true, state.gold, state)
	assert_false(arrow.disabled)
	assert_false(panel._tower_card._blocker.visible)
	assert_false(mine.disabled)
	assert_false(panel._trap_card._blocker.visible)
	panel.free()


## The bar shows a few big sections (orders, army, building); the building section holds
## several pages behind small tabs, and hides when none of them is available.
func test_sections_hold_pages_behind_small_tabs() -> void:
	var bar := CommandBar.new()
	tree.root.add_child(bar)
	bar.add_page(CommandBar.ORDERS, "Orders", "", Label.new())
	bar.add_section(&"build", "Building", "")
	bar.add_page(&"walls", "Walls & gate", "", Label.new(), &"build")
	bar.add_page(&"traps", "Traps", "", Label.new(), &"build")
	assert_eq(bar.section_of(&"traps"), &"build")
	bar.show_page(&"traps")
	assert_true(bar._tab_buttons[&"walls"].visible, "a shared section shows its small tabs")
	bar.show_page(CommandBar.ORDERS)
	assert_false(bar._tab_buttons[&"walls"].visible, "only for the open section")
	bar._open_section(&"build")
	assert_eq(bar.current, &"traps", "a section reopens on the page left last")
	bar.set_available(&"walls", false)
	bar.set_available(&"traps", false)
	assert_eq(bar.current, CommandBar.ORDERS)
	assert_false(bar._section_buttons[&"build"].visible, "an empty section hides")
	bar.free()


func test_four_gate_buttons_name_their_fronts_and_only_open_the_clicked_gate() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var world := SimWorld.new(db, 23, db.siege.march_field(true))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	panel.bind_scenario(world.siege)
	panel.update_scenario(world, [])
	var labels: PackedStringArray = []
	var target := -1
	for id: int in panel._gates._buttons:
		var button := panel._gates._buttons[id]
		labels.append(button.text)
		if button.text == str(TranslationServer.translate(&"Upper left")):
			target = id
	assert_eq(labels.size(), 4)
	assert_eq(labels.count(str(TranslationServer.translate(&"Upper right"))), 1)
	assert_eq(labels.count(str(TranslationServer.translate(&"Lower right"))), 1)
	assert_eq(labels.count(str(TranslationServer.translate(&"Lower left"))), 1)
	assert_true(wall.west_section(target))
	if target < 0:
		panel.free()
		return
	var accepted: Array[int] = []
	panel.order_requested.connect(
		func(action: SiegeCommand.Action, index: int, _profile: StringName, _site: int) -> void:
			assert_eq(index, target)
			world.siege.set_gate(world, action, index)
			accepted.append(index)
	)
	panel._gates._buttons[target].pressed.emit()
	panel.update_scenario(world, [])
	panel._buttons[SiegeCommand.Action.OPEN_GATE].pressed.emit()
	assert_eq(accepted, [target])
	for id: int in panel._gates._buttons:
		assert_eq(wall.segment(id).passable(), id == target)
	panel.free()


func test_west_gate_popup_does_not_copy_toggle_state_from_the_east_gate_tab() -> void:
	var panel := SiegePanel.new()
	var popup := WallPopup.new()
	popup.siege_panel = panel
	tree.root.add_child(panel)
	tree.root.add_child(popup)
	var world := SimWorld.new(db, 23, db.siege.march_field(true))
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	var wall := siege.fortress
	var east := wall.segment(wall.gate_index)
	var west: SiegeSegment
	for piece in wall.ring.rear_sections():
		if piece.gate:
			west = piece
			break
	assert_true(west != null)
	if west == null:
		popup.free()
		panel.free()
		return
	siege.set_gate(world, SiegeCommand.Action.OPEN_GATE, east.index)
	siege.set_gate(world, SiegeCommand.Action.LOWER_GRATE, east.index)
	panel.bind_scenario(siege)
	panel.choose_gate(east.index)
	panel.update_scenario(world, [])
	assert_eq(panel._buttons[SiegeCommand.Action.OPEN_GATE].text, "Close gate")
	assert_eq(panel._buttons[SiegeCommand.Action.LOWER_GRATE].text, "Raise grate")
	panel.order_requested.connect(
		func(action: SiegeCommand.Action, index: int, _profile: StringName, _site: int) -> void:
			assert_eq(index, west.index)
			siege.set_gate(world, action, index)
	)
	var point := BattleSpace.project(wall.center(west), wall.height * 0.5)
	assert_true(popup.try_open(world, point, Vector2(360.0, 240.0), Vector2(1280.0, 720.0)))
	popup.refresh(world)
	popup._ring_door.pressed.emit()
	assert_true(west.passable(), "west's own popup opens its door, despite the different tab state")
	popup._ring_grate.pressed.emit()
	assert_false(west.passable(), "the west portcullis stays a separate barrier")
	assert_true(east.leaves_open)
	assert_false(east.grate_raised)
	popup.free()
	panel.free()
