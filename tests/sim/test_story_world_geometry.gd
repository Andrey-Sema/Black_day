extends TestCase

const KEY := "battle_geometry"
const RAVEN := "raven_keep"
const IRON := "iron_chapel"
const GENERATION := 98372
const Geometry = preload("res://src/sim/story/story_world_geometry.gd")


func _catalog(db: GameDB, id: String, raw: Variant, old_castle: Variant = null) -> StoryCatalog:
	var main: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var before: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryCatalog.PROLOGUE_PATH)
	)
	for row: Dictionary in main["entries"]:
		if row["id"] == id:
			row.erase("castle")
			if old_castle != null:
				row["castle"] = old_castle
			row[KEY] = raw
	return StoryCatalog.parse(JSON.stringify(main), db, JSON.stringify(before))


func _state(db: GameDB, id: String) -> CampaignState:
	var profile := StoryProfile.new()
	profile.prologue_done = db.story.prologue.duplicate()
	if id == IRON:
		profile.completed = PackedStringArray([db.story.start, StoryOpening.RIDGE])
	return profile.prepare(db, id)


func test_strictly_bounded_geometry_declarations() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for shape in range(1, 8):
		assert_empty(_catalog(db, RAVEN, {"field": "west_march", "shape": shape}).errors)
	assert_empty(_catalog(db, IRON, {"field": "expedition", "shape": 0}).errors)
	for recipe: Variant in [
		{},
		null,
		{"field": "west_march", "shape": 0},
		{"field": "west_march", "shape": 2.5},
		{"field": "west_march", "shape": "2"},
		{"field": "west_march", "shape": 8},
		{"field": "expedition", "shape": 0},
		{"field": "west_march", "shape": 2, "water": []},
	]:
		assert_false(_catalog(db, RAVEN, recipe).errors.is_empty(), str(recipe))
	assert_false(_catalog(db, RAVEN, {"field": "west_march", "shape": 2}, 1).errors.is_empty())
	assert_false(_catalog(db, IRON, {"field": "expedition", "shape": 2}).errors.is_empty())
	assert_false(_catalog(db, IRON, {"field": "west_march", "shape": 2}).errors.is_empty())
	var saved := _catalog(db, RAVEN, {"field": "west_march", "shape": 2})
	assert_empty(saved.errors)
	db.story = saved
	(saved.nodes[RAVEN] as Dictionary)["terrain"] = "ford"
	assert_eq(_state(db, RAVEN), null, "a changed unsupported recipe must fail before preparation")
	db.siege.castle(2).side_gate = 999
	assert_false(
		_catalog(db, RAVEN, {"field": "west_march", "shape": 2}).errors.is_empty(),
		"missing physical flank gates"
	)


func test_defense_constructs_the_same_selected_map_for_preview_and_native_replay() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.story = _catalog(db, RAVEN, {"field": "west_march", "shape": 2})
	assert_empty(db.story.errors)
	var state := _state(db, RAVEN)
	if state == null:
		fail("authored defense must prepare")
		return
	assert_eq(db.story.castle(RAVEN), 2)
	assert_eq(state.fort.get("castle"), 2)
	var preview := CampaignFort.saved_battle(db, state.fort)
	assert_eq(preview.fortress.ring.shape_id, 2)
	assert_eq(preview.fortress.side_gates.size(), 2)
	var shape := db.siege.castle(2)
	assert_eq(preview.fortress.ring.bastion_blocks.size() >= shape.bastions.size(), true)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	assert_eq(config["castle"], state.building_count("castle"), "keep upgrade is not map shape")
	assert_eq((config["fort"] as Dictionary)["castle"], 2)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.fortress.ring.shape_id, 2)
	assert_eq(world.siege.fortress.side_gates.size(), 2)
	# Reconstruct the historical geometry even if the current catalog's authored map changes.
	var packed := replay.to_json()
	db.story = _catalog(db, RAVEN, {"field": "west_march", "shape": 1})
	var historical := BattleSetup.from_replay(db, Replay.from_json(packed))
	assert_eq(SiegeLayout.capture(historical.siege), SiegeLayout.capture(world.siege))
	db.story = _catalog(db, RAVEN, {"field": "west_march", "shape": 2})
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, GENERATION):
		fail("selected defense shape must run natively: %s" % SiegeRefusal.text())
		return
	runner.start(20)
	runner.collect()
	assert_eq(world.cpp_ticks, 20)
	assert_false(world.cpp_failed)


func test_expedition_replay_captures_only_the_supported_default_ring() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var recipe := {"field": "expedition", "shape": 0}
	db.story = _catalog(db, IRON, recipe)
	assert_empty(db.story.errors)
	var state := _state(db, IRON)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	assert_eq(config.get(KEY), recipe)
	assert_eq(config["castle"], state.building_count("castle"))
	assert_eq(db.story.castle(IRON), 0)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.siege.fortress.ring.shape_id, 0)
	assert_eq(world.siege.fortress.side_gates.size(), 0)
	if NativeBridge.available() and NativeBridge.enabled:
		var runner := SimRunner.new(world, false)
		if not runner.begin_assault(state, GENERATION + 1):
			fail("default expedition must run natively: %s" % SiegeRefusal.text())
			return
		runner.start(20)
		runner.collect()
		assert_eq(world.cpp_ticks, 20)
		assert_false(world.cpp_failed)
	config[KEY] = {"field": "expedition", "shape": 2}
	var invalid := BattleSetup.from_replay(db, replay)
	assert_eq(invalid.siege, null)
	config[KEY] = recipe
	config.erase(StoryCatalog.EXPEDITION_CONTRACT)
	assert_eq(BattleSetup.from_replay(db, replay).siege, null)
	(db.story.nodes[IRON] as Dictionary)[KEY] = {"field": "expedition", "shape": 2}
	var after_edit := CampaignBattle.scenario(state, db)
	assert_eq(
		BattleSetup.from_replay(db, after_edit).siege,
		null,
		"an invalid edit cannot silently compile to shape 0"
	)


func test_geometry_rejects_non_string_metadata_without_a_script_error() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var defense := {"field": "west_march", "shape": 2}
	var assault := {"field": "expedition", "shape": 0}
	assert_true(Geometry.valid(defense, db.siege, false))
	assert_true(Geometry.valid(assault, db.siege, true))
	for value: Variant in [true, 1, [], {}, null]:
		assert_false(Geometry.valid({"field": value, "shape": 2}, db.siege, false))
		assert_false(Geometry.valid({"field": value, "shape": 0}, db.siege, true))
		for key: String in ["terrain", "layout"]:
			var row := {"battle_geometry": defense, key: value}
			assert_false(Geometry.authored(row, db.siege, false), str(row))
			assert_true(Geometry.authored({key: value}, db.siege, false), "geometry absent")
	assert_true(
		Geometry.authored(
			{"battle_geometry": defense, "terrain": "plain", "layout": "plain"}, db.siege, false
		)
	)
