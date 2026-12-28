extends TestCase
## A small authored fork, unrelated to the opening missions and the current campaign balance.

const START := "qa_fork_start"
const WEST := "qa_fork_west"
const EAST := "qa_fork_east"
const LEFT := "qa_fork_left"
const RIGHT := "qa_fork_right"
const COMMON := "qa_fork_common"


static func _mission(id: String, x: int, y: int, exits: Array[String]) -> Dictionary:
	return {
		"id": id,
		"name": id,
		"act": 1,
		"at": [x, y],
		"next": exits,
		"seed": 1129,
		"difficulty": 0,
		"oaths": 0,
		"budget": 1337,
		"seconds": 75,
		"days": 1,
		"palette": 1,
		"reward": "powder",
		"relic": "",
		"battle_role": "defense",
		"scene": [{"speaker": "captain", "line": "A test-only road."}],
	}


static func _story(pairs: Variant) -> Dictionary:
	var option := {"id": "qa_fork_bonus", "name": "Fixture bonus", "effect": "gold"}
	return {
		"start": START,
		"finale": COMMON,
		"act_opponents": ["local_lord"],
		"route_pairs": pairs,
		"entries":
		[
			_mission(START, 0, 1, [WEST, EAST]),
			_mission(WEST, 1, 0, [LEFT, COMMON]),
			_mission(EAST, 1, 1, [RIGHT, COMMON]),
			_mission(LEFT, 2, 0, []),
			_mission(COMMON, 2, 1, []),
			_mission(RIGHT, 2, 2, []),
		],
		"research": [],
		"relics": [option],
		"specialties": [option],
	}


func _win(profile: StoryProfile, db: GameDB, id: String) -> bool:
	var state := profile.prepare(db, id)
	if state == null:
		fail("The campaign could not prepare " + id)
		return false
	state.day = state.duration
	state.phase = CampaignState.Phase.VICTORY
	if not profile.record_victory(db):
		fail("The campaign could not record " + id)
		return false
	return true


func test_authored_pair_can_take_both_roads_in_either_order() -> void:
	var db := GameDB.load_default(20)
	db.story = StoryCatalog.parse(JSON.stringify(_story([[WEST, EAST]])), db)
	assert_empty(db.story.errors)
	for first: String in [WEST, EAST]:
		var second := EAST if first == WEST else WEST
		var first_exit := LEFT if first == WEST else RIGHT
		var second_exit := RIGHT if first == WEST else LEFT
		var profile := StoryProfile.new()
		if not _win(profile, db, START) or not _win(profile, db, first):
			return
		assert_eq(profile.unlocked(db.story), PackedStringArray([first_exit, COMMON, second]))
		var signed := StoryCodec.encode(profile)
		profile = StoryCodec.decode(signed, db)
		if profile == null:
			fail("The first branch win must survive the signed profile")
			return
		assert_eq(StoryCodec.encode(profile), signed)
		if not _win(profile, db, second):
			return
		assert_eq(profile.unlocked(db.story), PackedStringArray([second_exit, COMMON, first_exit]))
		assert_eq(profile.renown_earned(db.story), 2, "both roads count as one stage")
		var both := StoryCodec.decode(StoryCodec.encode(profile), db)
		if both == null:
			fail("The second branch win must survive the signed profile")
			return
		var next := both.prepare(db, first_exit)
		if next == null:
			fail("The earlier branch exit is still available after loading the second win")
			return
		assert_eq(next.days_before, 2, "the spare road does not advance the campaign a day")


func test_an_ordinary_fork_does_not_allow_backtracking() -> void:
	var db := GameDB.load_default(20)
	db.story = StoryCatalog.parse(JSON.stringify(_story([])), db)
	assert_empty(db.story.errors)
	var profile := StoryProfile.new()
	if not _win(profile, db, START) or not _win(profile, db, WEST):
		return
	assert_eq(profile.unlocked(db.story), PackedStringArray([LEFT, COMMON]))
	assert_eq(profile.prepare(db, EAST), null)


func test_invalid_pair_references_and_ambiguous_entries_fail_at_load() -> void:
	var db := GameDB.load_default(20)
	for pairs: Variant in [
		null,
		{},
		[[WEST]],
		[[WEST, "missing_mission"]],
		[[WEST, 3]],
		[[WEST, WEST]],
		[[WEST, EAST], [EAST, WEST]],
		[[WEST, LEFT]],
		[[LEFT, RIGHT]],
	]:
		var catalog := StoryCatalog.parse(JSON.stringify(_story(pairs)), db)
		assert_true("paired route" in " ".join(catalog.errors), str(pairs))
	var asymmetric := _story([[WEST, EAST]])
	var entries: Array = asymmetric["entries"]
	var detour := _mission("qa_fork_detour", 1, 2, [WEST])
	entries.insert(1, detour)
	var start: Dictionary = entries[0]
	start["next"] = [EAST, detour["id"]]
	var catalog := StoryCatalog.parse(JSON.stringify(asymmetric), db)
	assert_true("paired route" in " ".join(catalog.errors), str(catalog.errors))


func test_duplicate_exit_is_not_two_choices() -> void:
	var db := GameDB.load_default(20)
	var definition := _story([])
	var entries: Array = definition["entries"]
	var west: Dictionary = entries[1]
	west["next"] = [COMMON, COMMON]
	# Keep the left scene reachable without a third exit.
	var east: Dictionary = entries[2]
	east["next"] = [RIGHT, LEFT]
	var catalog := StoryCatalog.parse(JSON.stringify(definition), db)
	assert_true("duplicate route" in " ".join(catalog.errors), str(catalog.errors))


func test_an_authored_mission_may_omit_its_optional_relic() -> void:
	var db := GameDB.load_default(20)
	var definition := _story([])
	var entries: Array = definition["entries"]
	var start: Dictionary = entries[0]
	start.erase("relic")
	db.story = StoryCatalog.parse(JSON.stringify(definition), db)
	assert_empty(db.story.errors)
	var profile := StoryProfile.new()
	assert_true(_win(profile, db, START))
	assert_empty(profile.relics)
	assert_eq(profile.unlocked(db.story), PackedStringArray([WEST, EAST]))
