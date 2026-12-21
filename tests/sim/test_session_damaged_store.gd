extends TestCase
## A powder store damaged in an earlier battle keeps its health into the courtyard night
## (version 47). Cinder Yard's second night used to be refused at tick 0 (Town.fits: powder
## store hp): the core took the yard's store only whole or blown up.
const FIXTURE := "res://tests/sim/fixtures/cinder_yard_d2_raid.json"
const Town = preload("res://src/sim/siege/siege_session_town.gd")


func test_courtyard_raid_with_a_damaged_store_runs_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("Cinder Yard's second night must load")
		return
	state.fort["warehouse"] = 70
	state.buildings["warehouse"] = 1
	if not CampaignBattle.begin(state, true):
		fail("the campaign begins the raid")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(w.siege.powder_hp, 70)
	assert_true(Town.first(w), "a courtyard night")
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits the damaged store: %s" % SimRoute.refusal(w, true))
		return
	runner.start(200)
	runner.collect()
	assert_true(runner.live.stopped.is_empty() and not w.cpp_failed)
	assert_true(w.siege.powder_hp <= 70, "the store keeps its damage")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())
