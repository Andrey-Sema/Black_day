extends TestCase
## Range rings (0.18.0): selected shooters and towers show how far they reach.

const ACTION := SiegeCommand.Action


func test_selected_shooters_and_towers_near_the_pointer_show_their_reach() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var siege := world.siege
	var archers := world.spawn_squad(&"archer", 0, Vector2(700, 300), Vector2.RIGHT)
	var pikes := world.spawn_squad(&"pikeman", 0, Vector2(700, 400), Vector2.RIGHT)
	var selection := Selection.new(0)
	selection.select_ids(PackedInt32Array([archers.id, pikes.id]))
	var far := Vector2(-5000, -5000)
	var rings := RangeRings.rings(world, selection, far, false, &"")
	assert_eq(rings.size(), 2, "shooters and melee squads show their own reach")
	assert_eq(rings[0][1], archers.def.attack_range + archers.def.radius)
	assert_eq(rings[1][1], pikes.def.attack_range + pikes.def.radius)
	var section := siege.fortress.segments[1]
	var site := roundi(section.center())
	var command := SiegeCommand.create(1, ACTION.BUILD_TOWER, 1, PackedInt32Array(), &"arrow")
	command.spot = site
	assert_eq(command.validate(world), "")
	command.apply(world)
	var tower := siege.towers[site]
	assert_eq(RangeRings.rings(world, Selection.new(0), far, false, &"").size(), 0, "hidden")
	var near := RangeRings.rings(world, Selection.new(0), tower.point(siege.fortress), false, &"")
	assert_eq(near.size(), 1, "the tower under the pointer")
	assert_eq(near[0][1], TowerLines.reach(siege, tower))
	assert_eq(RangeRings.rings(world, Selection.new(0), far, false, &"", tower).size(), 1)
	assert_eq(
		(
			RangeRings
			. rings(world, Selection.new(0), tower.point(siege.fortress), true, &"", tower)
			. size()
		),
		1,
		"selected and hovered towers keep one ring"
	)
	assert_eq(RangeRings.rings(world, Selection.new(0), far, true, &"").size(), 1, "building")
	var placing := RangeRings.rings(world, Selection.new(0), far, false, &"cannon")
	assert_eq(placing.size(), 1, "the tower about to be placed")
	assert_eq(placing[0][0], far)
	assert_eq(placing[0].size(), 5, "a cannon shows its sector, not a ring (0.21.0)")
	assert_eq(near[0].size(), 3, "a bow tower shoots all round")


func test_clicking_a_tower_only_fortifies_the_selected_tower() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 75, 0, 0)
	CampaignSupplyFixture.stock(db, state)
	var area := Vector2(610, 325)
	assert_eq(CampaignFort.change(state, db, ACTION.BUILD_TOWER, -1, &"arrow", -1, area), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var tower := world.siege.works.tower_at(area, 0.0)
	var foot := FieldWorksArt.tower_foot(world.siege, tower)
	var click := TowerArt.pick_bounds(foot, tower).get_center()
	var overlay := Control.new()
	tree.root.add_child(overlay)
	var popup := TowerPopup.new()
	overlay.add_child(popup)
	assert_true(popup.try_open(world, click, 1.0))
	popup.refresh(world, state, Transform2D.IDENTITY)
	assert_eq(popup.selected_tower(world.siege), tower)
	assert_true(
		(
			popup.position.y > foot.y
			or popup.position.y + popup.size.y <= overlay.get_viewport_rect().end.y
		)
	)
	var queued: Array[SiegeCommand] = []
	popup.work_requested.connect(func(command: SiegeCommand) -> void: queued.append(command))
	popup._range.pressed.emit()
	assert_eq(queued[0].point, area)
	assert_eq(queued[0].operation, ACTION.UPGRADE_RANGE)
	var gold := state.gold
	tower.hp -= 60
	state.fort = CampaignFort.snapshot(world.siege)
	popup.refresh(world, state, Transform2D.IDENTITY)
	assert_false(popup._repair.disabled)
	popup._repair.pressed.emit()
	var repair := queued[1]
	assert_eq(repair.point, area)
	assert_eq(
		CampaignFort.change(
			state, db, repair.operation, repair.target, &"", repair.spot, repair.point
		),
		""
	)
	assert_eq(state.gold, gold - CampaignTowerRepair.price(state))
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(popup.selected_tower(world.siege).hp, tower.max_hp(world.siege.catalog))
	popup.refresh(world, state, Transform2D.IDENTITY)
	assert_true(popup._repair.disabled)
	popup._demolish.pressed.emit()
	assert_eq(queued[2].point, area)
	assert_eq(queued[2].operation, ACTION.DEMOLISH)
	overlay.free()
