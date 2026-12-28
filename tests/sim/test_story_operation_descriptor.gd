extends TestCase

const OPERATION := "new_keep_operation"
const OTHER_ROAD := "new_road_operation"
const GENERATION := 98331


func _story(db: GameDB, original: String, id: String, opener: Dictionary) -> StoryCatalog:
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var rows: Array = raw["entries"]
	if raw["start"] == original:
		raw["start"] = id
	for row: Dictionary in rows:
		if row["id"] == original:
			row["id"] = id
			row["opening"] = opener
		var exits: Array = row["next"]
		if original in exits:
			exits[exits.find(original)] = id
	for pair: Array in raw["route_pairs"]:
		if original in pair:
			pair[pair.find(original)] = id
	return StoryCatalog.parse(JSON.stringify(raw), db)


func test_new_keep_id_reuses_the_reserve_operation_without_its_story_reward() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var original := StoryProfile.new().prepare(db, StoryOpening.RAVEN)
	assert_true(CampaignBattle.begin(original, false))
	var replay := CampaignBattle.scenario(original, db)
	var settings: Dictionary = replay.setup["campaign"]
	var legacy: Dictionary = settings["opening_v1"]
	assert_eq(legacy, {"kind": "reserve", "radius": 100.0, "seconds": 6.0, "reward": 24.0})
	var old := BattleSetup.from_replay(db, replay)
	assert_true(old.opening != null)
	var opener := {"kind": "reserve", "radius": 100, "seconds": 6, "when": "before_final"}
	var clone_db := GameDB.load_default(SimWorld.TICK_RATE)
	clone_db.story = _story(clone_db, StoryOpening.RAVEN, OPERATION, opener)
	if not clone_db.story.errors.is_empty():
		fail("Reusable operation fixture must load: %s" % clone_db.story.errors)
		return
	var state := StoryProfile.new().prepare(clone_db, OPERATION)
	if state == null or not CampaignBattle.begin(state, false):
		fail("The renamed scene must start through the campaign")
		return
	var authored := CampaignBattle.scenario(state, clone_db)
	var reopened := Replay.from_json(authored.to_json())
	if reopened == null:
		fail("The authored operation must survive replay encoding")
		return
	var world := BattleSetup.from_replay(clone_db, reopened)
	if world.opening == null or old.opening == null:
		fail("Both scenes must install the same reserve operation")
		return
	assert_eq(authored.rng_seed, replay.rng_seed)
	assert_eq(world.opening.checksum(), old.opening.checksum())
	assert_eq(world.checksum(), old.checksum(), "the same imported battle before its first tick")
	if NativeBridge.enabled and NativeBridge.available():
		var runner := SimRunner.new(world, false)
		var legacy_runner := SimRunner.new(old, false)
		if not legacy_runner.begin_defense(original, GENERATION - 1):
			fail("The owner admits the original reserve")
			return
		if not runner.begin_defense(state, GENERATION):
			fail(
				"The owner admits the same reserve at a new ID: %s" % SimRoute.refusal(world, true)
			)
			return
		runner.start(20)
		runner.collect()
		assert_eq(world.cpp_ticks, 20)
		assert_true(runner.live.stopped.is_empty() and not world.cpp_failed)
		legacy_runner.start(20)
		legacy_runner.collect()
		assert_eq(old.cpp_ticks, 20)
		assert_eq(world.checksum(), old.checksum(), "the same native battle after 20 ticks")
	world.opening.complete = true
	state.powder = 0
	StoryOpening.finish(state, world)
	assert_eq(state.powder, 0, "Raven's reward is not part of a reserve operation")
	state.day = state.duration
	var last := CampaignBattle.scenario(state, clone_db)
	var last_settings: Dictionary = last.setup["campaign"]
	assert_false(last_settings.has("opening_v1"), "the reserve is not repeated on the final day")


func test_new_escort_does_not_set_the_salt_road_flag() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var opener := {"kind": "escort", "radius": 136, "speed": 72, "when": "final"}
	db.story = _story(db, StoryOpening.SALT, OTHER_ROAD, opener)
	if not db.story.errors.is_empty():
		fail("Reusable escort fixture must load: %s" % db.story.errors)
		return
	var profile := StoryProfile.new()
	profile.completed.append(StoryOpening.RAVEN)
	var state := profile.prepare(db, OTHER_ROAD)
	if state == null:
		fail("The renamed road must be reachable")
		return
	var first := CampaignBattle.scenario(state, db)
	var first_settings: Dictionary = first.setup["campaign"]
	assert_false(first_settings.has("opening_v1"))
	state.day = state.duration
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	if world.opening == null:
		fail("The last day must start the declared escort")
		return
	assert_eq(world.opening.kind, "escort")
	world.opening.complete = true
	StoryOpening.finish(state, world)
	assert_false(state.opening_convoy_saved, "Salt's flag belongs to its own route")


func test_invalid_operation_descriptors_are_not_loaded() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var reserve := {"kind": "reserve", "radius": 100, "seconds": 6, "when": "before_final"}
	assert_true(_story(db, StoryOpening.RAVEN, OPERATION, reserve).errors.is_empty())
	var wrong_day := reserve.duplicate()
	wrong_day["when"] = "final"
	var borrowed := reserve.duplicate()
	borrowed["reward"] = 24
	var unsupported := reserve.duplicate()
	unsupported["reward_flag"] = "salt"
	var legacy := reserve.duplicate()
	legacy.erase("when")
	var fractional := reserve.duplicate()
	fractional["seconds"] = 6.5
	for broken: Dictionary in [wrong_day, borrowed, unsupported, legacy, fractional]:
		assert_false(_story(db, StoryOpening.RAVEN, OPERATION, broken).errors.is_empty())
	var relief := {"kind": "relief", "seconds": 90, "squads": 2, "when": "first"}
	assert_false(_story(db, StoryOpening.RAVEN, OPERATION, relief).errors.is_empty())
	assert_true(_story(db, StoryOpening.RIDGE, OPERATION, relief).errors.is_empty())
