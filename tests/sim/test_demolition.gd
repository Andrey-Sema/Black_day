extends TestCase
## Demolishing towers and courtyard buildings between battles gives back part of the price,
## less for damaged works (0.18.0, a player's request).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _campaign() -> CampaignState:
	return CampaignState.start(db, 19, AssaultDirector.Difficulty.VETERAN, 0)


func _battle(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_the_refund_shrinks_with_lost_health() -> void:
	var economy := db.rules.economy
	assert_eq(CampaignDemolition.refund_percent(economy, 100, 100), 70)
	assert_eq(CampaignDemolition.refund_percent(economy, 80, 100), 50, "1 point per % lost")
	assert_eq(CampaignDemolition.refund_percent(economy, 20, 100), 0, "never below nothing")


func test_a_wall_tower_comes_down_for_most_of_its_price() -> void:
	var state := _campaign()
	CampaignSupplyFixture.stock(db, state)
	var towers := _battle(state).siege.towers.size()
	var before := state.gold
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"arrow"), "")
	var price := before - state.gold
	var world := _battle(state)
	assert_eq(world.siege.towers.size(), towers + 1)
	var built := world.siege.tower_on(1)
	assert_eq(CampaignDemolition.quote_tower(state, db, 1, built.site), price * 70 / 100)
	assert_eq(CampaignDemolition.wall_tower(state, db, 1, built.site), "")
	assert_eq(state.gold, before - price + price * 70 / 100, "70% of the price came back")
	assert_eq(_battle(state).siege.towers.size(), towers, "the tower is gone")
	assert_empty(state.audit(), "the refund passes the ledger audit")


func test_a_damaged_tower_gives_back_less() -> void:
	var state := _campaign()
	CampaignSupplyFixture.stock(db, state)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"arrow"), "")
	var world := _battle(state)
	var tower := world.siege.tower_on(1)
	var price := CampaignDemolition.tower_price(state, db.rules.economy, tower)
	tower.hp = tower.max_hp(db.siege) * 80 / 100
	state.fort = CampaignFort.snapshot(world.siege)
	var before := state.gold
	assert_eq(CampaignDemolition.wall_tower(state, db, 1, tower.site), "")
	var percent := CampaignDemolition.refund_percent(
		db.rules.economy, tower.hp, tower.max_hp(db.siege)
	)
	assert_true(percent <= 51 and percent >= 49, "about 50%% at 80%% health (%d)" % percent)
	assert_eq(state.gold - before, price * percent / 100)


func test_a_courtyard_building_comes_down_but_the_house_stays() -> void:
	var state := _campaign()
	var point := Vector2(690.0, 810.0)
	var before := state.gold
	assert_eq(state.build(db, "smithy", point), "")
	var price := before - state.gold
	assert_true(state.buildings.has("smithy"))
	var refund := CampaignDemolition.quote_work(state, db, point)
	assert_eq(refund, price * 70 / 100)
	assert_eq(CampaignDemolition.work(state, db, point), "")
	assert_false(state.buildings.has("smithy"), "the smithy is gone")
	assert_eq(_battle(state).siege.works.buildings.size(), 0)
	assert_eq(state.gold, before - price + refund)
	assert_false(CampaignDemolition.work(state, db, point).is_empty())
	assert_eq(state.gold, before - price + refund, "a second sale cannot refund twice")
	assert_empty(state.audit())
	if state.can_build("house"):
		assert_eq(state.build(db, "house", point), "")
		assert_eq(
			CampaignDemolition.work(state, db, point),
			"This building cannot be demolished.",
			"tearing the house down and raising it again would grant its townsfolk twice"
		)


func test_demolition_is_no_battle_order() -> void:
	var state := _campaign()
	var world := _battle(state)
	var order := SiegeCommand.create(1, SiegeCommand.Action.DEMOLISH, 1, PackedInt32Array(), &"")
	assert_false(order.validate(world).is_empty())
	state.phase = CampaignState.Phase.ASSAULT
	assert_eq(
		CampaignDemolition.wall_tower(state, db, 1, -1), "Demolish in the morning or at night."
	)


func test_a_click_on_a_wall_tower_names_it_by_its_site() -> void:
	var state := _campaign()
	var world := _battle(state)
	var tower: SiegeTower = world.siege.towers.values()[0]
	var placing := BuildPlacement.new()
	placing.arm(SiegeCommand.Action.DEMOLISH, &"")
	var order := placing.command(world, MarchFortress.tower_foot(world.siege, tower.site))
	assert_eq(order.spot, tower.site)
	assert_eq(order.target, tower.section)
	assert_false(order.point.is_finite(), "a wall tower, not a point on the field")
	var flow := CampaignFlow.new()
	flow.state = state
	flow.db = db
	var before := state.gold
	flow.fortify(world, order)
	assert_true(state.gold > before, flow.notice)
	assert_true(flow.notice.begins_with("Demolished"))


func test_field_sale_removes_only_the_field_wall() -> void:
	var state := _campaign()
	var at := Vector2(720.0, 1130.0)
	var before := state.gold
	var action := SiegeCommand.Action.BUILD_WALL
	assert_eq(CampaignFort.change(state, db, action, -1, &"along", -1, at), "")
	var price := before - state.gold
	var world := _battle(state)
	var wall := world.siege.works.wall_at(at)
	if wall == null:
		fail("built wall is missing")
		return
	var placing := BuildPlacement.new()
	placing.arm(SiegeCommand.Action.DEMOLISH, &"")
	var order := placing.command(world, BattleSpace.project(wall.center, 10.0))
	assert_eq(order.profile, SiegeCommand.DEMOLISH_FIELD_WALL)
	assert_eq(order.point, wall.center, "the visible wall, not the ground behind it")
	assert_false(order.validate(world).is_empty(), "no demolition during an assault")
	var flow := CampaignFlow.new()
	flow.state = state
	flow.db = db
	flow.fortify(world, order)
	assert_eq(state.gold, before - price + price * 70 / 100)
	var rebuilt := _battle(state)
	assert_eq(rebuilt.siege.works.wall_at(at), null)
	var original := rebuilt.siege.fortress.segments[0]
	assert_true(original.hp > 0)
	assert_eq(
		CampaignDemolition.field_wall(state, db, rebuilt.siege.fortress.center(original)),
		"Choose a field wall."
	)
	var after := state.gold
	flow.fortify(rebuilt, order)
	assert_eq(state.gold, after, "a second click cannot refund a missing wall")
	assert_empty(state.audit())


func test_front_wall_sale_opens_navigation_and_cannot_refund_twice() -> void:
	var state := _campaign()
	var world := _battle(state)
	var wall := world.siege.fortress
	var section := wall.segments[1]
	var center := wall.center(section)
	var front := center + Vector2(wall.half_width + 5.0, 0.0)
	var inside := center - Vector2(wall.half_width + 5.0, 0.0)
	assert_true(wall.blocks_line(front, inside, 0.0))
	var placing := BuildPlacement.new()
	placing.arm(SiegeCommand.Action.DEMOLISH, &"")
	var command := placing.command(world, BattleSpace.project(center, wall.height))
	assert_eq(command.profile, SiegeCommand.DEMOLISH_RAMPART)
	assert_eq(command.target, section.index)
	assert_false(command.validate(world).is_empty())
	var before := state.gold
	var expected := CampaignDemolition.rampart_refund(state, section)
	assert_true(expected > 0)
	var flow := CampaignFlow.new()
	flow.state = state
	flow.db = db
	flow.fortify(world, command)
	assert_eq(flow.notice, "Demolished: %d gold came back." % expected)
	assert_eq(state.gold, before + expected)
	var after := _battle(state)
	assert_false(after.siege.fortress.blocks_line(front, inside, 0.0))
	assert_true(after.siege.fortress.segment(section.index).dismantled)
	flow.fortify(after, command)
	assert_eq(state.gold, before + expected, "a second command cannot sell the same segment")
	assert_false(
		CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section.index, &"").is_empty()
	)
	MasonRepairs.everything(state)
	assert_eq(_battle(state).siege.fortress.segment(section.index).hp, 0)
	assert_empty(state.audit())


func test_damaged_perimeter_wall_sale_survives_a_signed_save() -> void:
	var state := _campaign()
	state.fort["west_field"] = true
	var world := _battle(state)
	var wall := world.siege.fortress
	var section: SiegeSegment
	for piece in wall.ring.pieces:
		if wall.west_section(piece.index) and not piece.gate:
			section = piece
			break
	if section == null:
		fail("western wall is missing")
		return
	section.hp = section.max_hp * 80 / 100
	state.fort = CampaignFort.snapshot(world.siege)
	var before := state.gold
	var expected := CampaignDemolition.rampart_refund(state, section)
	assert_true(expected > 0)
	assert_true(expected < state.economy.field_wall_cost * 70 / 100)
	assert_eq(CampaignDemolition.rampart(state, db, world, section.index), "")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	if loaded == null:
		fail("wall sale must survive a signed checkpoint")
		return
	assert_eq(loaded.gold, before + expected)
	var after := _battle(loaded)
	var cleared := after.siege.fortress.segment(section.index)
	assert_true(cleared.dismantled)
	assert_true(cleared.passable())
	after.siege.repair_wall(after, cleared, cleared.max_hp)
	assert_eq(cleared.hp, 0)
	assert_empty(loaded.audit())


func test_gate_and_tower_sections_are_not_sellable() -> void:
	var state := _campaign()
	CampaignSupplyFixture.stock(db, state)
	var world := _battle(state)
	var gate := world.siege.fortress.gate_index
	var before := state.gold
	assert_false(CampaignDemolition.rampart(state, db, world, gate).is_empty())
	assert_eq(state.gold, before)
	var section := world.siege.fortress.segments[1].index
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, section, &"arrow"), ""
	)
	before = state.gold
	assert_false(CampaignDemolition.rampart(state, db, _battle(state), section).is_empty())
	assert_eq(state.gold, before)


func test_selling_a_rear_wall_via_popup_targets_that_wall() -> void:
	var state := _campaign()
	var world := _battle(state)
	var wall := world.siege.fortress
	var piece: SiegeSegment
	for candidate in wall.ring.pieces:
		if (
			wall.west_section(candidate.index)
			and not candidate.gate
			and candidate.center() > wall.ring.north_y + wall.ring.module_span
		):
			piece = candidate
			break
	if piece == null:
		fail("rear wall is missing")
		return
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	panel.bind_scenario(world.siege)
	var popup := WallPopup.new()
	popup.siege_panel = panel
	tree.root.add_child(popup)
	var requests := SiegeRequests.new()
	panel.order_requested.connect(requests.request.bind(PackedInt32Array()))
	var point := BattleSpace.project(wall.center(piece), wall.height)
	assert_true(popup.try_open(world, point, Vector2(400, 300), Vector2(1280, 720)))
	popup.refresh(world, state)
	assert_true(popup._sell_wall.visible and not popup._sell_wall.disabled)
	popup._sell_wall.pressed.emit()
	assert_eq(requests.pending.size(), 1)
	if not requests.pending.is_empty():
		assert_eq(requests.pending[0].target, piece.index)
		assert_eq(requests.pending[0].profile, SiegeCommand.DEMOLISH_RAMPART)
	popup.free()
	panel.free()


func test_field_placement_never_upgrades_the_market() -> void:
	var state := _campaign()
	assert_eq(state.build(db, "market"), "")
	var world := _battle(state)
	var point := CampaignBuildings.default_site(world.siege, "market", 0)
	assert_true(CampaignBuildings.blocker(world.siege, point).is_empty())
	var gold := state.gold
	var saved := state.fort.duplicate(true)
	assert_false(state.build(db, "market", point).is_empty())
	assert_eq(state.building_count("market"), 1)
	assert_eq(state.gold, gold)
	assert_eq(state.fort, saved)
	var price := state.building_price("market")
	assert_eq(state.build(db, "market"), "", "the explicit upgrade still works")
	assert_eq(state.building_count("market"), 2)
	assert_eq(state.gold, gold - price)
	assert_eq(state.fort, saved, "an upgrade does not move the building")


func test_automatic_placement_refuses_a_full_courtyard_without_charging() -> void:
	var state := _campaign()
	assert_eq(state.build(db, "market"), "")
	db.siege.rules["building_room_x"] = 10000
	db.siege.rules["building_room_y"] = 10000
	var gold := state.gold
	var saved := state.fort.duplicate(true)
	assert_eq(state.build(db, "barracks"), "Too close to another work.")
	assert_eq(state.building_count("barracks"), 0)
	assert_eq(state.gold, gold)
	assert_eq(state.fort, saved)


func test_warehouse_rebuild_checks_other_buildings_without_charging_on_failure() -> void:
	var state := _campaign()
	assert_eq(state.build(db, "market"), "")
	state.buildings.erase("warehouse")
	state.fort["warehouse"] = 0
	var old_gold := state.gold
	var saved := state.fort.duplicate(true)
	db.siege.rules["building_room_x"] = 10000
	db.siege.rules["building_room_y"] = 10000
	assert_eq(state.build(db, "warehouse"), "Too close to another work.")
	assert_eq(state.powder_cap(), state.economy.base_powder)
	assert_eq(state.gold, old_gold)
	assert_eq(state.fort, saved)
