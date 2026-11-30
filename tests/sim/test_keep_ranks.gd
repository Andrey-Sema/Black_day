extends TestCase
## What each tier needs before it is hired (0.16.0): barracks for tier 3, a School of War for
## tier 4, the castle at rank 2 for tier 5, each on its own; and the School of War's drill.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_each_tier_asks_for_its_own_building() -> void:
	var state := CampaignState.start(db, 41, 0, 0)
	state.phase = CampaignState.Phase.MORNING
	state.gold = 20000  # set directly: this test is about the locks, not the ledger
	var tier3 := db.get_unit(&"crossbowman")
	var tier4 := db.get_unit(&"halberdier")
	var tier5 := db.get_unit(&"musketeer")
	assert_eq([tier3.tier, tier4.tier, tier5.tier], [3, 4, 5])
	assert_eq(state.hire(db, &"swordsman"), "", "tier 2 needs nothing")
	for def: UnitDef in [tier3, tier4, tier5]:
		assert_false(state.hire(db, def.id).is_empty(), "tier %d is locked at first" % def.tier)
	state.buildings["castle"] = 2
	assert_eq(state.hire(db, tier5.id), "", "the castle at rank 2 opens tier 5")
	assert_false(state.hire(db, tier3.id).is_empty(), "but not tier 3")
	assert_false(state.hire(db, tier4.id).is_empty(), "nor tier 4")
	state.buildings["barracks"] = 1
	assert_eq(state.hire(db, tier3.id), "", "barracks open tier 3")
	assert_false(state.hire(db, tier4.id).is_empty())
	assert_eq(state.build(db, "war_school"), "", "the School of War is built")
	assert_eq(state.hire(db, tier4.id), "", "and opens tier 4")


func test_the_school_of_war_drills_the_garrison() -> void:
	var state := CampaignState.start(db, 42, 0, 0)
	state.phase = CampaignState.Phase.MORNING
	state.gold = 2000
	assert_eq(state.build(db, "war_school"), "")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var rules := db.rules.buildings
	var drilled := 0
	for squad in world.squads:
		if squad.team == 0 and squad.drill != null:
			drilled += int(squad.drill.damage_percent >= rules.war_school_damage_percent)
			assert_true(squad.drill.guard_percent >= rules.war_school_guard_percent)
	assert_eq(drilled, state.roster.size(), "every squad of the roster")
