extends TestCase
## The first day of Act 1 defenses after the scripted garrison's morning (StoryBot.prepare: a
## courtyard, buildings, doctrine, crews and shooters posted on the wall) runs on the C++ owner
## and matches the frozen reference tick by tick (docs/ACT1_CPP.md). Covers the screen drill
## under five built towers, the leftover-gold reserves, crossfire lane scoring, foot lane
## recovery at the wall, the bastion wall foot and the rally walk back to a free wall run.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 62431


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


func _morning(id: String, ticks: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.completed = _completed_before(db, id)
	story.prepare(db, id)
	StoryBot.prepare(db, story.battle)
	story = StoryCodec.decode(StoryCodec.encode(story), db)
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	assert_true(CampaignBattle.begin(story.battle, false))
	assert_true(CampaignBattle.begin(other.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(story.battle, db, GEN):
		fail("%s morning refused" % id)
		return
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("%s morning mismatch at tick %d" % [id, tick])
			return
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, ticks)
	assert_eq(w.get_winner(), 0)
	assert_true(CampaignBattle.settle(other.battle, w))
	assert_true(trial.settle(story.battle, GEN))
	assert_true(StoryCodec.encode(story) == StoryCodec.encode(other))


func test_raven_keep_morning() -> void:
	_morning("raven_keep", 6285)


func test_salt_road_morning() -> void:
	_morning("salt_road", 5257)


func test_linden_gate_morning() -> void:
	_morning("linden_gate", 5342)


func test_cinder_yard_morning() -> void:
	_morning("cinder_yard", 5428)
