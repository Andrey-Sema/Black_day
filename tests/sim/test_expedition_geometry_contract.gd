extends TestCase

const MISSION := "iron_chapel"
const MARKER := "expedition_contract_v1"
const FRONT := {
	"faction": "barons",
	"terrain": "ford",
	"weather": "rain",
	"layout": "plain",
	"objective": "hold"
}


func _catalog(db: GameDB, additions: Dictionary) -> StoryCatalog:
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var rows: Array = raw["entries"]
	for row: Dictionary in rows:
		if row["id"] == MISSION:
			row.merge(additions, true)
	return StoryCatalog.parse(JSON.stringify(raw), db)


func _battle(db: GameDB) -> CampaignState:
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray([db.story.start, StoryOpening.RIDGE])
	var state := profile.prepare(db, MISSION)
	assert_true(CampaignBattle.begin(state, false))
	return state


func test_explicit_constructor_rejects_unrealized_geometry_and_front() -> void:
	var db := GameDB.load_default(20)
	# Preserve legacy data admission; this does not claim that the shapes/front run in C++.
	assert_empty(_catalog(db, {"castle": 2}).errors)
	assert_empty(_catalog(db, FRONT).errors)
	for metadata: Dictionary in [
		{"battle_role": "assault"},
		{"expedition_defense": "north"},
		{"expedition_garrison": ["brace"]},
		{"opening": {"kind": "relief", "seconds": 20, "squads": 1, "when": "first"}}
	]:
		assert_empty(_catalog(db, metadata).errors, str(metadata))
		var wrong_shape := metadata.duplicate(true)
		wrong_shape["castle"] = 2
		assert_false(_catalog(db, wrong_shape).errors.is_empty(), str(wrong_shape))
		var wrong_front := metadata.duplicate(true)
		wrong_front.merge(FRONT, true)
		assert_false(_catalog(db, wrong_front).errors.is_empty(), str(wrong_front))
	assert_false(_catalog(db, {"battle_role": "assault", "terrain": "ford"}).errors.is_empty())


func test_supported_authored_assault_marks_and_runs_its_actual_contract() -> void:
	var db := GameDB.load_default(20)
	var old := _battle(db)
	var original := CampaignBattle.scenario(old, db)
	var old_settings: Dictionary = original.setup["campaign"]
	assert_false(old_settings.has(MARKER))
	db.story = _catalog(db, {"battle_role": "assault"})
	assert_empty(db.story.errors)
	var state := _battle(db)
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	assert_eq(settings.get(MARKER), true)
	var copy := Replay.from_json(replay.to_json())
	var world := BattleSetup.from_replay(db, copy)
	assert_true(world.siege != null and world.assault_player != null)
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var runner := SimRunner.new(world, false)
	if not runner.begin_assault(state, 98371):
		fail("The supported plain assault must be admitted: %s" % SiegeRefusal.text())
		return
	runner.start(20)
	runner.collect()
	assert_eq(world.cpp_ticks, 20)
	assert_true(runner.live.stopped.is_empty())


func test_marked_invalid_replay_never_creates_a_siege_owner_or_loses_state() -> void:
	var db := GameDB.load_default(20)
	db.story = _catalog(db, {"battle_role": "assault"})
	var state := _battle(db)
	var original := CampaignBattle.scenario(state, db)
	var checkpoint := CampaignCodec.encode(state)
	for bad: Dictionary in [FRONT, {"terrain": "ford"}, {MARKER: false}, {MARKER: "true"}]:
		var replay := Replay.from_json(original.to_json())
		var settings: Dictionary = replay.setup["campaign"]
		settings.merge(bad, true)
		var world := BattleSetup.from_replay(db, replay)
		assert_true(world.siege == null, str(bad))
		assert_true(SiegeSession.start_expedition(world, 98372) == null)
		assert_eq(CampaignCodec.encode(state), checkpoint)
	# A catalog shape can't be inferred from the home fort's 'castle' building count in replay.
	db.story = _catalog(db, {"battle_role": "assault", "castle": 3})
	var wrong_shape := BattleSetup.from_replay(db, original)
	assert_true(wrong_shape.siege == null)
	assert_eq(CampaignCodec.encode(state), checkpoint)
