extends TestCase

const KEY := "expedition_garrison"
const BASE := "iron_chapel"
const NEW_ID := "pike_court_operation"
const GENERATION := 98361


func _catalog(db: GameDB, original: String, id: String, draft: Variant) -> StoryCatalog:
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var rows: Array = data["entries"]
	for row: Dictionary in rows:
		if row["id"] == original:
			row["id"] = id
			row[KEY] = draft
			row["relic"] = ""
		var exits: Array = row["next"]
		if original in exits:
			exits[exits.find(original)] = id
	for pair: Array in data["route_pairs"]:
		if original in pair:
			pair[pair.find(original)] = id
	return StoryCatalog.parse(JSON.stringify(data), db)


func _prepare(db: GameDB, id: String) -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray([db.story.start, StoryOpening.RIDGE])
	return profile.prepare(db, id)


func test_only_bounded_faction_roles_are_valid_assault_drafts() -> void:
	var db := GameDB.load_default(20)
	assert_empty(_catalog(db, BASE, NEW_ID, ["brace", "line"]).errors)
	var too_many: Array[String] = []
	too_many.resize(db.rules.director.story_garrison_squads[0] + 1)
	too_many.fill("line")
	for invalid: Variant in [[], ["archer"], ["line", 1], "line", null, too_many]:
		assert_false(_catalog(db, BASE, NEW_ID, invalid).errors.is_empty())
	assert_false(_catalog(db, StoryOpening.SALT, "not_an_assault", ["line"]).errors.is_empty())


func test_authored_paid_garrison_survives_native_replay_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var legacy := _prepare(db, BASE)
	assert_true(CampaignBattle.begin(legacy, false))
	var old := CampaignBattle.scenario(legacy, db)
	var old_settings: Dictionary = old.setup["campaign"]
	assert_false(old_settings.has(KEY), "ordinary campaign replays are unchanged")
	var old_world := BattleSetup.from_replay(db, old)
	var varied := false
	for squad in old_world.allied_squads(0):
		varied = varied or squad.def.id != &"pikeman"
	assert_true(varied, "the shipped Iron Chapel draft is not a pike-only garrison")
	db.story = _catalog(db, BASE, NEW_ID, ["brace"])
	if not db.story.errors.is_empty():
		fail("A renamed authored assault must load")
		return
	var state := _prepare(db, NEW_ID)
	if state == null or not CampaignBattle.begin(state, false):
		fail("The renamed assault must start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	if not settings.has(KEY):
		fail("The paid draft must travel in the replay")
		return
	assert_eq(settings[KEY], ["brace"])
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.assault_player.director.policy, old_world.assault_player.director.policy)
	var army := world.allied_squads(0)
	assert_true(not army.is_empty())
	var cost := 0
	for squad in army:
		assert_eq(squad.def.id, &"pikeman")
		cost += squad.def.cost_gold
	var director := world.assault_player.director
	assert_eq(DataConvert.to_int(director.spent.get("army")), cost)
	var total := director.purse
	for paid: int in director.spent.values():
		total += paid
	assert_eq(total, world.assault_player.enemy_budget, "the existing purse pays everything")
	var reopened := Replay.from_json(replay.to_json())
	var row := db.story.nodes[NEW_ID]
	# The saved draft, not a newly authored list, is used when replaying the battle.
	row[KEY] = ["special"]
	var mirror := BattleSetup.from_replay(db, reopened)
	assert_eq(mirror.checksum(), world.checksum())
	row[KEY] = ["brace"]
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var first := SimRunner.new(world, false)
	var second := SimRunner.new(mirror, false)
	if (
		not first.begin_assault(state, GENERATION)
		or not second.begin_assault(state, GENERATION + 1)
	):
		fail("The same native owner accepts the authored draft: %s" % SiegeRefusal.text())
		return
	if not _finish(first) or not _finish(second):
		return
	assert_eq(world.tick, mirror.tick)
	assert_eq(world.checksum(), mirror.checksum())
	assert_eq(first.live.winner, second.live.winner)
	assert_true(first.live.settle(state, world))
	assert_false(first.live.settle(state, world))
	assert_eq(state.day, 2)
	assert_empty(state.audit())


func test_malformed_garrison_replay_is_not_a_regular_assault() -> void:
	var db := GameDB.load_default(20)
	var state := _prepare(db, BASE)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	settings[KEY] = ["bad_role"]
	var w := BattleSetup.from_replay(db, replay)
	assert_true(w.siege == null)
	assert_true(SiegeSession.start_expedition(w, GENERATION) == null)
	settings[KEY] = ["brace"]
	settings.erase("fortress_director_v1")
	var legacy := BattleSetup.from_replay(db, replay)
	assert_true(legacy.siege == null, "a draft cannot disappear in the old expedition mode")


func _finish(runner: SimRunner) -> bool:
	var world := runner.world
	while runner.live.winner == SimWorld.NO_WINNER and world.tick < world.siege.assault_end:
		runner.start(mini(100, world.siege.assault_end - world.tick))
		runner.collect()
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty() or world.cpp_failed:
			fail("Native assault stopped at %d: %s" % [world.tick, runner.live.stopped])
			return false
	assert_eq(world.cpp_ticks, world.tick)
	assert_true(runner.live.winner != SimWorld.NO_WINNER)
	return runner.live.winner != SimWorld.NO_WINNER
