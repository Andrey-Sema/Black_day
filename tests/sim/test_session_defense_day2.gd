extends TestCase
## The second morning of Act 1 runs on the C++ owner (docs/ACT1_CPP.md: C++ is the reference
## for day two). The first day and its raid are played on C++ and settled by the owner's
## receipt, as the game does; day two then still matches the frozen reference tick by tick
## through its opening (the owner alone plays on from there), which
## pins the rules it adds: the wave's front answers yesterday's intelligence (pavises
## against shooters), shields screen the ram, the courtyard stands on the second day, the
## barn and the walls' doctrine guard are imported, and the western column weighs its own
## losses on recruit too.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 62431

## Ticks the frozen reference is compared for. From there the owner alone is the standard of a
## second day (docs/ACT1_CPP.md). Since yesterday's towers stay ruins (0.37.0) the battles take
## another course and part from the reference sooner: at Linden the keep's archers shoot at tick
## 1266, whom the reference denies the garrison's own damage bonus; at Raven a lone swordsman
## steps over the rubble of a corner differently at tick 1754.
const COMPARED := {"raven_keep": 1700, "linden_gate": 1200}

## How the last day two ended on the owner.
var _winner: int = SimWorld.NO_WINNER
var _ticks: int = 0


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


## One battle on the C++ owner alone, settled by its receipt.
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


## The scene's second morning after the scripted garrison's first day and raid on C++.
func _second_morning(db: GameDB, id: String) -> StoryProfile:
	var story := StoryProfile.new()
	story.completed = _completed_before(db, id)
	story.prepare(db, id)
	var state := story.battle
	StoryBot.prepare(db, state)
	if not _owner(db, state, false, GEN + 1):
		return null
	if state.phase == CampaignState.Phase.NIGHT and CampaignBattle.raid_due(state):
		if not _owner(db, state, true, GEN + 2):
			return null
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	state.ransom()
	assert_true(state.advance())
	assert_eq(state.day, 2)
	state.doctrine["castle"] = maxi(1, Doctrine.rank(state.doctrine, "castle"))  # lime mortar
	StoryBot.prepare(db, state)
	return StoryCodec.decode(StoryCodec.encode(story), db)


## Day two on both owners in step until the outcome; the world at the end, or null.
func _day_two(db: GameDB, id: String) -> SimWorld:
	var story := _second_morning(db, id)
	if story == null:
		return null
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	assert_true(CampaignBattle.begin(story.battle, false))
	assert_true(CampaignBattle.begin(other.battle, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(other.battle, db))
	assert_eq(w.commander.camp_day, 2)
	assert_true(w.commander.intel != null)
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var trial := Day.new()
	if not trial.begin(story.battle, db, GEN):
		fail("day two refused")
		return null
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == trial.session.snapshot())
	var ruins := 0
	for tower: SiegeTower in w.siege.towers.values():
		ruins += int(tower.hp == 0)
	assert_true(ruins > 0, "the towers lost yesterday stand as ruins")
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("day two mismatch at tick %d" % tick)
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
		if tick == COMPARED[id]:
			_finish(trial, story.battle)
			return w
	_winner = w.get_winner()
	_ticks = w.tick
	assert_true(CampaignBattle.settle(other.battle, w))
	assert_true(trial.settle(story.battle, GEN))
	assert_true(StoryCodec.encode(story) == StoryCodec.encode(other))
	return w


## The rest of the day on the owner alone, settled by its receipt.
func _finish(trial: Day, state: CampaignState) -> void:
	while DataConvert.to_int(trial.session.frame().winner) == SimWorld.NO_WINNER:
		if not trial.session.step():
			fail("the owner stopped at tick %d" % trial.session._tick)
			return
	_winner = DataConvert.to_int(trial.session.frame().winner)
	_ticks = trial.session._tick
	assert_true(trial.settle(state, GEN))


func test_raven_keep_second_morning_holds() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var w := _day_two(db, "raven_keep")
	if w == null:
		return
	assert_eq(_winner, 0)
	assert_eq(_ticks, 6285)
	var pavise := false
	for s in w.squads:
		pavise = pavise or s.def.id == &"pavise"
	for c in w.corpses:
		pavise = pavise or (c.team == 1 and c.def.id == &"pavise")
	assert_true(pavise, "yesterday's shooters bring pavises to the front")


func test_linden_gate_second_morning_falls() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var w := _day_two(db, "linden_gate")
	if w == null:
		return
	# The scripted morning does not hold Linden's second day on either owner.
	assert_eq(_winner, 1)
	assert_eq(_ticks, 4680)
	assert_true(w.siege.wall_guard > 0, "the walls' doctrine guard is imported")
