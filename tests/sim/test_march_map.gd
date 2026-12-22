extends TestCase


func test_all_outer_sites_can_be_built_and_recalled_from_a_checkpoint() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 22, 0, 0)
	CampaignSupplyFixture.stock(db, state)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.bounds, db.siege.march_field())
	var segments := world.siege.fortress.segments.size()
	assert_eq(segments, 2 * roundi(db.siege.number("march_sections")))
	assert_eq(world.siege.towers.size(), 3)
	for flank: int in [0, segments - 1]:
		assert_eq(
			CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, flank, &"arrow"), ""
		)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	var other := BattleSetup.from_replay(db, CampaignBattle.scenario(restored, db))
	for flank: int in [0, segments - 1]:
		var tower := other.siege.tower_on(flank)
		assert_true(tower != null and tower.hp > 0, "the flank tower came back from the save")
		if tower == null:
			continue
		assert_eq(tower.site, WallTowerWorks.platform_site(other.siege.fortress, flank))
		var foot := MarchFortress.tower_foot(other.siege, tower.site)
		assert_true(MarchFortress.pick_tower(other.siege, foot) == tower)


func test_replays_and_checkpoints_from_the_five_section_map_keep_their_coordinates() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 22, 0, 0)
	var old := BattleSetup.commander_replay(22, 0, 0)
	old.setup.erase("layout")
	var world := BattleSetup.from_replay(db, old)
	assert_eq(world.bounds, BattleSetup.FIELD)
	state.fort = CampaignFort.snapshot(world.siege)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	var other := BattleSetup.from_replay(db, CampaignBattle.scenario(restored, db))
	assert_eq(other.bounds, world.bounds)
	assert_eq(other.siege.fortress.gate_index, 2)
	assert_eq(CampaignFort.snapshot(other.siege), state.fort)
