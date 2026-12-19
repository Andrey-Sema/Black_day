extends TestCase
## "Continue" in the middle of a C++ defense after the first day: the night raid and the
## second morning are restored by the owner from the saved scenario alone (BattleSave keeps
## the replay and the proof; SiegeLive.restore replays it up to the saved tick and must
## reach the same proof and owner snapshot).
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const GEN := 62711
const SAVED_AT := 400


func _completed_before(db: GameDB, id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var cursor := id
	while cursor != db.story.start:
		var parent := ""
		for prior: String in db.story.order:
			if cursor in db.story.next_after(prior):
				parent = prior
				break
		if parent.is_empty():
			break
		out.insert(0, parent)
		cursor = parent
	return out


## One whole battle on the C++ owner alone, settled by its receipt.
func _owner(db: GameDB, state: CampaignState, raid: bool, generation: int) -> bool:
	if not CampaignBattle.begin(state, raid):
		fail("raid=%s: the campaign refused to begin" % raid)
		return false
	var trial := Day.new()
	if not trial.begin(state, db, generation):
		fail("raid=%s: the owner refused" % raid)
		return false
	var end := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db)).siege.assault_end
	while trial.session._tick < end + 2400:
		if not trial.session.step():
			break
	if not trial.settle(state, generation):
		fail("raid=%s: the owner's receipt did not settle" % raid)
		return false
	return true


## Plays [param state]'s next battle on C++ to SAVED_AT, then restores it in a fresh world
## from the same scenario, as BattleSession._load_battle does.
func _save_and_continue(db: GameDB, state: CampaignState, raid: bool) -> void:
	if not CampaignBattle.begin(state, raid):
		fail("raid=%s: the campaign refused to begin" % raid)
		return
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("raid=%s on C++: %s" % [raid, SimRoute.refusal(w, true)])
		return
	runner.start(SAVED_AT)
	runner.collect()
	assert_eq(w.tick, SAVED_AT)
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	var proof := Proof.claim(w)
	assert_true(proof.begins_with(Proof.DEFENSE_DOMAIN))
	var restored := BattleSetup.from_replay(db, replay)
	var resumed := SimRunner.new(restored, false)
	if not resumed.begin_defense(state, GEN + 1):
		fail("raid=%s: the restored battle was not admitted" % raid)
		return
	var orders: Array[SimCommand] = []
	if not resumed.live.restore(restored, SAVED_AT, orders, proof):
		fail("raid=%s: the owner could not restore the saved battle" % raid)
		return
	assert_eq(restored.tick, SAVED_AT)
	var left := runner.live.owner.snapshot()
	var right := resumed.live.owner.snapshot()
	# The generation differs by design; everything after it must match.
	assert_true(left.slice(2) == right.slice(2), "restored owner differs from the saved one")
	assert_true(resumed.live.enable_display(restored))


func _first_day(db: GameDB) -> CampaignState:
	var story := StoryProfile.new()
	story.completed = _completed_before(db, "raven_keep")
	story.prepare(db, "raven_keep")
	var state := story.battle
	StoryBot.prepare(db, state)
	if not _owner(db, state, false, GEN - 2):
		return null
	return state


func test_continue_raven_night_raid_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var state := _first_day(db)
	if state == null:
		return
	assert_true(CampaignBattle.raid_due(state))
	_save_and_continue(db, state, true)


func test_continue_raven_second_morning_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var state := _first_day(db)
	if state == null:
		return
	if CampaignBattle.raid_due(state) and not _owner(db, state, true, GEN - 1):
		return
	state.ransom()
	assert_true(state.advance())
	assert_eq(state.day, 2)
	StoryBot.prepare(db, state)
	_save_and_continue(db, state, false)
