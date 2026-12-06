extends TestCase
## Tenements: at most six, 250 gold each, rent per enemy slain and every morning.


func test_six_tenements_pay_rent_for_kills_and_mornings() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var economy := db.rules.economy
	var state := CampaignState.start(db, 21, 1, 0)
	assert_eq(state.building_price("tenement"), 250)
	state.open_balance("legacy", 7000)
	assert_false(state.can_build("tenement"))
	for i in 6:
		assert_eq(state.build(db, "house"), "")
		assert_eq(state.build(db, "tenement"), "")
		assert_false(state.can_build("tenement"), "one tenement per housing level")
	assert_false(state.can_build("tenement"), "six at most")
	assert_eq(state.building_count("tenement"), 6)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.winner = 0
	world.supplies.kills = 30
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(_entries(state, "rent"), [30 * 2 * 6], "2 gold per kill from each house")
	state.pay("hire", state.gold - 100)  # far from the gold limit, so nothing is cut off
	assert_true(state.advance())
	var income: Array[int] = _entries(state, "income")
	var base := economy.income + 6 * economy.tenement_daily
	assert_eq(income.back(), base, "100 a morning from each house")
	assert_empty(state.audit(), "the rent passes the gold ledger")


func test_tenements_survive_a_save() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 22, 1, 0)
	for i in 2:
		assert_eq(state.build(db, "house"), "")
		assert_eq(state.build(db, "tenement"), "")
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null, "the save loads")
	assert_eq(copy.building_count("tenement"), 2)
	assert_eq(CampaignBattle.rent(copy, 10), 40)


static func _entries(state: CampaignState, reason: String) -> Array[int]:
	var amounts: Array[int] = []
	for row: Array in state.ledger.to_array():
		if str(row[1]) == reason:
			amounts.append(DataConvert.to_int(row[2]))
	return amounts


func test_historical_unsupported_tenements_do_not_payout_or_block_save() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 42, 1, 0)
	assert_eq(state.build(db, "house"), "")
	state.buildings["tenement"] = 3
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null)
	assert_eq(copy.building_count("tenement"), 3)
	assert_eq(Settlement.paying_tenements(copy), 1)
	assert_eq(CampaignBattle.rent(copy, 10), 20)
	assert_eq(DawnForecast.income(copy) - db.rules.economy.income, 100)
	assert_false(copy.can_build("tenement"))
