extends TestCase
## The first night raid of Raven Keep after the scripted garrison's morning (StoryBot.prepare)
## runs on the C++ owner (docs/ACT1_CPP.md: C++ is the reference for raids). The raid picks
## its lane by NightRaid's score, brings a ladder against standing masonry, forms a screen
## under the built towers (the turtle keeps the formation pace) and its saboteur blasts the
## section. This one still matches the frozen reference tick by tick, which pins those rules.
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


## Plays one battle on both owners in step; false (after a failure) on any difference.
func _both(db: GameDB, story: StoryProfile, other: StoryProfile, raid: bool) -> SimWorld:
	assert_true(CampaignBattle.begin(story.battle, raid))
	assert_true(CampaignBattle.begin(other.battle, raid))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(story.battle, db, GEN):
		fail("raid=%s refused" % raid)
		return null
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("raid=%s mismatch at tick %d" % [raid, tick])
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(CampaignBattle.settle(other.battle, w))
	assert_true(trial.settle(story.battle, GEN))
	assert_true(StoryCodec.encode(story) == StoryCodec.encode(other))
	return w


func test_raven_keep_first_night_raid() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := StoryProfile.new()
	story.completed = _completed_before(db, "raven_keep")
	story.prepare(db, "raven_keep")
	StoryBot.prepare(db, story.battle)
	story = StoryCodec.decode(StoryCodec.encode(story), db)
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	if _both(db, story, other, false) == null:
		return
	assert_true(CampaignBattle.raid_due(story.battle))
	var w := _both(db, story, other, true)
	if w == null:
		return
	assert_eq(w.get_winner(), 0)
	assert_eq(w.tick, 2091)
	var ladder := false
	for m in w.siege.machines:
		ladder = ladder or m.profile.id == &"ladder"
	assert_true(ladder, "a ladder against the standing wall")
