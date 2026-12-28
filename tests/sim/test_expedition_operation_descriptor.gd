extends TestCase

const ORIGINAL := "iron_chapel"
const NEW_ID := "northern_fort_operation"
const KEY := "expedition_defense"
const GENERATION := 98341


func _catalog(db: GameDB, original: String, renamed: String, plan: Variant) -> StoryCatalog:
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var rows: Array = raw["entries"]
	for row: Dictionary in rows:
		if row["id"] == original:
			row["id"] = renamed
			row[KEY] = plan
			row["relic"] = ""
		var exits: Array = row["next"]
		if original in exits:
			exits[exits.find(original)] = renamed
	for pair: Array in raw["route_pairs"]:
		if original in pair:
			pair[pair.find(original)] = renamed
	return StoryCatalog.parse(JSON.stringify(raw), db)


func _state(db: GameDB, id: String) -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	profile.completed.append(StoryOpening.RIDGE)
	return profile.prepare(db, id)


func test_catalog_only_admits_named_opening_plans_on_assaults() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(_catalog(db, ORIGINAL, NEW_ID, "north").errors.is_empty())
	for invalid: Variant in ["unknown", "raid", ExpeditionDirector.Plan.NORTH, null]:
		assert_false(_catalog(db, ORIGINAL, NEW_ID, invalid).errors.is_empty())
	assert_false(_catalog(db, StoryOpening.SALT, "not_an_assault", "north").errors.is_empty())


func test_a_new_assault_fights_and_settles_using_its_authored_defense_plan() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var original := _state(db, ORIGINAL)
	assert_eq(ExpeditionDirector.select(original, db), ExpeditionDirector.Plan.SNIPERS)
	db.story = _catalog(db, ORIGINAL, NEW_ID, "north")
	if not db.story.errors.is_empty():
		fail("The new catalog must load: %s" % db.story.errors)
		return
	var state := _state(db, NEW_ID)
	if state == null or not CampaignBattle.begin(state, false):
		fail("The authored scene must start from the campaign map")
		return
	assert_eq(ExpeditionDirector.select(state, db), ExpeditionDirector.Plan.NORTH)
	state.seed_value += 17  # An authored opening does not depend on a sandbox seed bump.
	assert_eq(ExpeditionDirector.select(state, db), ExpeditionDirector.Plan.NORTH)
	state.seed_value -= 17
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	assert_eq(settings["fortress_director_v1"], ExpeditionDirector.Plan.NORTH)
	var reopened := Replay.from_json(replay.to_json())
	if reopened == null:
		fail("The authored assault must survive encoding")
		return
	var w := BattleSetup.from_replay(db, replay)
	var mirror := BattleSetup.from_replay(db, reopened)
	assert_eq(w.assault_player.director.policy, ExpeditionDirector.Plan.NORTH)
	assert_eq(mirror.checksum(), w.checksum())
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var first := SimRunner.new(w, false)
	var repeat := SimRunner.new(mirror, false)
	if (
		not first.begin_assault(state, GENERATION)
		or not repeat.begin_assault(state, GENERATION + 1)
	):
		fail("The C++ owner accepts the authored opening: %s" % SiegeRefusal.text())
		return
	if not _finish(first) or not _finish(repeat):
		return
	assert_eq(first.live.winner, 0, "the unopposed keep holds")
	assert_eq(first.live.winner, repeat.live.winner)
	assert_eq(w.tick, w.siege.assault_end)
	assert_eq(w.tick, mirror.tick)
	assert_eq(w.checksum(), mirror.checksum())
	assert_true(first.live.settle(state, w))
	assert_false(first.live.settle(state, w), "the owner receipt cannot pay twice")
	assert_eq(state.day, 2)
	assert_eq(state.expedition_front.get("policy"), ExpeditionDirector.Plan.NORTH)
	assert_empty(state.audit())
	assert_false(state.opening_convoy_saved)


func _finish(runner: SimRunner) -> bool:
	var w := runner.world
	while runner.live.winner == SimWorld.NO_WINNER and w.tick < w.siege.assault_end:
		runner.start(mini(100, w.siege.assault_end - w.tick))
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or w.cpp_failed:
			fail("The C++ battle stopped at %d: %s" % [w.tick, runner.live.stopped])
			return false
	assert_eq(w.cpp_ticks, w.tick)
	assert_true(runner.live.winner != SimWorld.NO_WINNER, "the native fight reaches an outcome")
	return runner.live.winner != SimWorld.NO_WINNER
