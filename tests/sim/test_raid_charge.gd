extends TestCase
## A night raid against a fragile gate brings a charge (NightRaid._equipment): White Mill's
## second night, where the battered west gate (89 hp) falls to one petard. The owner's raid
## plan used to refuse the charge at tick 0 and the night went to the GDScript path.
const FIXTURE := "res://tests/sim/fixtures/white_mill_d2_raid_charge.json"


func test_white_mill_second_raid_blasts_the_gate_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("White Mill's second night checkpoint must load")
		return
	assert_true(CampaignBattle.raid_due(state))
	if not CampaignBattle.begin(state, true):
		fail("the campaign begins the raid")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits the raid: %s" % SimRoute.refusal(w, true))
		return
	var charged := false
	var limit := w.siege.assault_end + 120 * SimWorld.TICK_RATE
	while runner.live.winner == SimWorld.NO_WINNER and w.tick < limit:
		runner.start(100)
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or w.cpp_failed:
			fail("the raid stopped at %d: %s" % [w.tick, runner.live.stopped])
			return
		for m in w.siege.machines:
			charged = charged or m.profile.id == &"petardier"
	assert_true(charged, "the raid brings a petardier to the gate")
	assert_true(runner.live.winner in [0, 1], "the raid has a C++ outcome")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())
