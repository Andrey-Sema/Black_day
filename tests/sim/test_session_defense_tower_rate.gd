extends TestCase
## The bow school's faster towers (CampaignCamp: siege.tower_rate, the reload of every tower
## is period * 100 / (100 + rate), SiegeWarfare.reload_ticks) on the C++ owner. The fixture is
## Raven Keep's real first morning after the scripted purchases with a school of three stages
## (agent B's batch); it was refused at tick 0 only for s.tower_rate. The owner now plays it
## tick for tick with the GDScript battle, so the towers reload at the same faster pace.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const RAVEN_SCHOOL_3 := "res://tests/sim/fixtures/raven_keep_d1_bow_school_3.json"
const GEN := 64391


func test_bow_school_towers_reload_faster_on_the_owner() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var text := FileAccess.get_file_as_string(RAVEN_SCHOOL_3)
	var state := CampaignCodec.decode(text, db, false, true)
	var other := CampaignCodec.decode(text, db, false, true)
	if state == null or other == null:
		fail("%s must load" % RAVEN_SCHOOL_3)
		return
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignBattle.begin(other, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other, db))
	assert_true(w.siege.tower_rate > 0, "the school speeds up the towers")
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(state, db, GEN):
		fail("refused at tick 0")
		return
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot(), "t0 snapshots match")
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("mismatch at tick %d" % tick)
			return
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(w.get_winner() != SimWorld.NO_WINNER, "an outcome")
	assert_true(CampaignBattle.settle(other, w))
	assert_true(trial.settle(state, GEN))
	assert_true(CampaignCodec.encode(state) == CampaignCodec.encode(other), "the same settlement")
