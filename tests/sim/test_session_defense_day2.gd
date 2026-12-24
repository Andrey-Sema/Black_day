extends TestCase
## The second morning of Act 1 runs on the C++ owner (docs/ACT1_CPP.md: C++ is the reference
## for day two). Historical ABI 76 dawn fixtures keep their complete frozen-reference
## comparison through the first two waves (the owner alone plays on from there), which
## pins the rules it adds: the wave's front answers yesterday's intelligence (pavises
## against shooters), shields screen the ram, the courtyard stands on the second day, the
## barn and the walls' doctrine guard are imported, and the western column weighs its own
## losses on recruit too.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Proof = preload("res://tools/act1_defense_replay.gd")
const GEN := 62431

## Ticks the frozen reference is compared for: two waves with their engines and walls. From
## there the owner alone is the standard of a second day (docs/ACT1_CPP.md).
const COMPARED := 2400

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


## Fixed signed dawn from main d48e670a / ABI 76, captured after real day one and raid.
## Keep the historical regression against identical inputs. The new paid-ruin morning
## is exercised separately on the authoritative C++ owner below.
func _day_two(db: GameDB, id: String) -> SimWorld:
	var path := "res://tests/sim/fixtures/%s_day2_abi76.json" % id
	var story := StoryCodec.decode(FileAccess.get_file_as_string(path), db)
	if story == null:
		fail("historical signed second morning did not load")
		return null
	assert_eq(story.battle.story_id, id)
	assert_eq(story.battle.day, 2)
	assert_eq(story.battle.phase, CampaignState.Phase.MORNING)
	for row: Dictionary in (story.battle.fort["towers"] as Dictionary).values():
		assert_true(DataConvert.to_int(row["hp"]) > 0, "historical fixture has no paid tower ruins")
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
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not trial.session.step() or rec.capture(w, GEN) != trial.session.snapshot():
			fail("day two mismatch at tick %d" % tick)
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
		if tick == COMPARED:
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
	assert_eq(_ticks, 4020)
	assert_true(w.siege.wall_guard > 0, "the walls' doctrine guard is imported")


## The new rule changes the paid rear battery available to the bot. Play the actual new
## morning, including its ruins, on C++; do not translate it back into the old setup.
func _native_ruin_morning(id: String) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.load_db()
	var story := _second_morning(db, id)
	if story == null:
		fail("the genuine second morning was not created")
		return
	var state := story.battle
	var wrecks: Array[int] = []
	for key: String in state.fort["towers"]:
		var row: Dictionary = state.fort["towers"][key]
		if DataConvert.to_int(row["hp"]) == 0:
			wrecks.append(int(key))
	assert_true(not wrecks.is_empty(), "the new morning retains the fallen paid battery")
	if not CampaignBattle.begin(state, false):
		fail("the second morning did not open")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GEN + 10):
		fail("the owner rejected the genuine ruin morning")
		return
	if not _play_ruin_morning(state, replay, world, runner, wrecks):
		return
	assert_eq(runner.live.winner, 0 if id == "raven_keep" else 1)
	assert_eq(world.tick, 6285 if id == "raven_keep" else 4680)
	_settle_ruin_morning(db, state, world, runner, wrecks)


func _settle_ruin_morning(
	db: GameDB, state: CampaignState, world: SimWorld, runner: SimRunner, wrecks: Array[int]
) -> void:
	if not runner.live.settle(state, world):
		fail("the new morning's native receipt did not settle")
		return
	var saved := state
	if runner.live.winner == 0:
		assert_eq(state.phase, CampaignState.Phase.NIGHT)
		saved = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
		if saved == null:
			fail("the settled night did not reload: %s" % CampaignCodec.trouble)
			return
	else:
		# Defeat cannot become a new checkpoint; the signed morning remains the retry point.
		assert_eq(state.phase, CampaignState.Phase.DEFEAT)
	for site in wrecks:
		var row: Dictionary = (saved.fort["towers"] as Dictionary).get(str(site), {})
		assert_eq(DataConvert.to_int(row.get("hp", -1)), 0, "paid ruin survives settlement")
	assert_empty(saved.audit())


func _play_ruin_morning(
	state: CampaignState, replay: Replay, world: SimWorld, runner: SimRunner, wrecks: Array[int]
) -> bool:
	var deadline := world.siege.assault_end + 2400
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < deadline:
		var previous := world.tick
		runner.start(50)
		runner.collect()
		if (
			world.cpp_failed
			or world.cpp_ticks != world.tick
			or world.tick <= previous
			or not runner.live.stopped.is_empty()
		):
			fail("the owner stopped at tick %d: %s" % [world.tick, runner.live.stopped])
			return false
		for site in wrecks:
			var tower: SiegeTower = world.siege.towers.get(site)
			if tower == null or tower.hp != 0 or tower.ready_at != 0:
				fail("paid ruin disappeared or fired at site %d" % site)
				return false
	if runner.live.winner not in [0, 1]:
		fail("the genuine battle did not reach a native result")
		return false
	assert_empty(world.validate())
	assert_eq(
		Proof.verify(state, replay, world, GEN + 11), "", "signed Continue reproduces the result"
	)
	return true


func test_raven_keep_real_ruin_morning_runs_on_the_owner() -> void:
	_native_ruin_morning("raven_keep")


func test_linden_gate_real_ruin_morning_runs_on_the_owner() -> void:
	_native_ruin_morning("linden_gate")
