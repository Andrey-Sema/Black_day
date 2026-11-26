extends TestCase


func test_all_outer_sites_can_be_built_and_recalled_from_a_checkpoint() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 22, 0, 0)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.bounds, Rect2(0, 0, 4096, 1664))
	assert_eq(world.siege.fortress.segments.size(), 13)
	assert_eq(world.siege.towers.size(), 3)
	for flank: int in [0, 12]:
		assert_eq(
			CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, flank, &"arrow"), ""
		)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	var other := BattleSetup.from_replay(db, CampaignBattle.scenario(restored, db))
	for flank: int in [0, 12]:
		assert_true(other.siege.towers.has(flank))
		var wall := other.siege.fortress
		assert_eq(
			MarchFortress.pick_site(wall, MarchFortress.site(wall, wall.segments[flank])), flank
		)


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
