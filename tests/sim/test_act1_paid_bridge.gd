extends TestCase
## An authentic funded day-four dawn, earned by the benchmark before the bridge policy.
## Only the test uses this save. The benchmark plays the earlier days normally.

const Play = preload("res://tools/act1_play.gd")
const Plan = preload("res://tools/act1_pale_plan.gd")
const Ladders = preload("res://tools/act1_pale_ladders.gd")
const DAWN := "res://tests/sim/fixtures/pale_bridge_d4_funded_morning.json"
const DAWN_SHA := "5cab13371d90c9241fc673c3c7b961d59f2800e2266666edfaeac471675760e2"
## Renaming only the old sanctuary ID to chapel in the proved payload gives this digest.
## Its price, point, HP, roster and shared wall seats are unchanged.
const PAID_SHA := "9a84c00372186d0631608d9fb3111b5f3ea7fba4b9d511d4c08a647f471d62f5"


func test_bridge_plan_requires_both_benchmark_options_and_normal_assist() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _dawn(db)
	if state == null:
		return
	var player := Play.new(db)
	assert_false(Plan.handles(state, player._paid_raid_enabled()))
	player.test_daily_gold = true
	assert_false(Plan.handles(state, player._paid_raid_enabled()))
	player.test_daily_gold = false
	player.tactical_assist = true
	assert_false(Plan.handles(state, player._paid_raid_enabled()))
	player.test_daily_gold = true
	assert_true(Plan.handles(state, player._paid_raid_enabled()))
	player.assist = false
	assert_false(Plan.handles(state, player._paid_raid_enabled()))
	player.assist = true
	player.prep = false
	assert_false(Plan.handles(state, player._paid_raid_enabled()))


func test_bridge_day_four_rebuilds_the_legal_paid_native_layout() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := _dawn(db)
	if state == null:
		return
	var plan := Plan.new()
	var prepared := plan.prepare_day(db, state)
	assert_eq(prepared, "", "all purchase and deployment quotes must clear")
	if not prepared.is_empty():
		return
	assert_eq(state.gold, 3844, "13935 less ordinary paid preparation of 10091")
	assert_eq(state.ledger.test_daily_amount(4), 5000)
	assert_eq(state.fit_count(), 267)
	assert_eq(state.roster.size(), 46)
	assert_eq(state.powder, 0)
	assert_eq(state.building_count("warehouse"), 0)
	assert_eq(state.building_count("chapel"), 1)
	assert_eq(state.building_count("cathedral"), 0)
	assert_eq(Doctrine.rank(state.doctrine, "war"), 4)
	assert_empty(state.audit())
	var signed := CampaignCodec.encode(state)
	assert_eq(signed.sha256_text(), PAID_SHA, "matches the previously proved legal preparation")
	state = CampaignCodec.decode(signed, db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("ordinary battle entry after reopening the paid morning")
		return
	var source := CampaignBattle.scenario(state, db)
	var runner := SimRunner.new(BattleSetup.from_replay(db, source), false)
	if not runner.begin_defense(state, 19332):
		fail("the real C++ owner must accept the paid roster and court")
		return
	assert_eq(Ladders.new(source, plan).preflight(runner.world, state), "")
	runner.start(1)
	runner.collect()
	assert_eq(runner.world.cpp_ticks, 1)
	assert_empty(runner.world.validate())


func _dawn(db: GameDB) -> CampaignState:
	var original := FileAccess.get_file_as_string(DAWN)
	assert_eq(original.sha256_text(), DAWN_SHA)
	var state := CampaignCodec.decode(original, db)
	if state == null:
		fail("the original signed benchmark dawn must reopen")
	return state
