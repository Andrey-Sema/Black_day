extends TestCase


func test_every_campaign_mission_has_portraits_for_its_cast_and_opponent() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_empty(db.story.errors)
	assert_eq(
		db.story.act_opponents,
		PackedStringArray(
			["local_lord", "imperial_king", "field_marshal", "black_shafrano", "black_shafrano"]
		)
	)
	var appearances: Dictionary[int, bool] = {}
	for id in db.story.order:
		var row := db.story.nodes[id]
		var act := DataConvert.to_int(row["act"])
		var foe := db.story.opponent(act)
		assert_true(StoryPanel.PORTRAITS.has(foe), id)
		var lines: Array = row["scene"]
		for line: Dictionary in lines:
			var speaker := str(line["speaker"])
			assert_true(StoryPanel.PORTRAITS.has(speaker), id)
			if speaker == foe:
				appearances[act] = true
	assert_eq(appearances.size(), StoryCatalog.ACT_COUNT)
	for portrait: Texture2D in StoryPanel.PORTRAITS.values():
		assert_eq(portrait.get_size(), Vector2(320, 400))


func test_an_opponent_cannot_speak_in_another_acts_scene() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(StoryCatalog.PATH))
	var entries: Array = raw["entries"]
	var first: Dictionary = entries[0]
	var lines: Array = first["scene"]
	var line: Dictionary = lines[0]
	line["speaker"] = "black_shafrano"
	var broken := StoryCatalog.parse(JSON.stringify(raw), db)
	assert_true("invalid content for raven_keep" in " ".join(broken.errors))
