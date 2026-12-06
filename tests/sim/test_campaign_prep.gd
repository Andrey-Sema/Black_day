extends TestCase
## "Prepare as yesterday" (CampaignPrep): walls first, then the old fortifications, then
## yesterday's squads, as far as gold allows.

const ACTION := SiegeCommand.Action


func test_one_click_repairs_rebuilds_and_rehires() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 11, 1, 0)
	CampaignSupplyFixture.stock(db, state)
	var bare := state.fort.duplicate(true)
	assert_eq(CampaignFort.change(state, db, ACTION.BUILD_TOWER, 2, &"arrow"), "")
	state.fort_plan = CampaignFort.plan_of(state.fort)
	state.fort = bare
	var walls: Array = state.fort["walls"]
	walls[1] = DataConvert.to_int(walls[1]) / 2
	state.hires_yesterday = PackedStringArray(["archer", "militia"])
	var squads := state.roster.size()
	var notices := CampaignPrep.morning(state, db)
	assert_eq(notices.size(), 3, "repair, rebuild, hire: %s" % [notices])
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.siege.fortress.segments[1].hp, world.siege.fortress.segments[1].max_hp)
	assert_true(world.siege.tower_on(2) != null, "the tower stands again")
	assert_eq(state.roster.size(), squads + 2, "yesterday's squads are back")
	assert_empty(state.audit(), "every coin through the ledger")


func test_walls_come_first_when_gold_is_short() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 12, 1, 0)
	var walls: Array = state.fort["walls"]
	walls[0] = 1
	state.hires_yesterday = PackedStringArray(["musketeer", "musketeer", "musketeer"])
	state.pay("test", state.gold - db.rules.economy.repair_cost * 3)
	var notices := CampaignPrep.morning(state, db)
	assert_true(DataConvert.to_int((state.fort["walls"] as Array)[0]) > 1, "the wall got mended")
	var last := notices[notices.size() - 1]
	assert_true(last.begins_with("Hired 0 of 3"), last)
	state.phase = CampaignState.Phase.ASSAULT
	assert_eq(CampaignPrep.morning(state, db).size(), 1, "nothing to do during a battle")
