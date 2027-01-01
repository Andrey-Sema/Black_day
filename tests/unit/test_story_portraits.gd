extends TestCase


func test_every_campaign_mission_has_portraits_for_its_cast_and_opponent() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_empty(db.story.errors)
	assert_eq(db.story.act_opponents, PackedStringArray(["local_lord"]))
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


func test_existing_bruno_prologue_briefing_has_its_own_portrait() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var panel := StoryPanel.new()
	tree.root.add_child(panel)
	panel.bind(db.story, StoryProfile.new(), "")
	assert_eq(panel._selected, "bruno_drill")
	var scene: Array = db.story.nodes["bruno_drill"]["scene"]
	var seen := false
	for index in scene.size():
		if str(scene[index]["speaker"]) != "bruno":
			continue
		panel._scene_index = index
		panel._show_scene()
		seen = true
		assert_eq(panel._portrait.texture.resource_path, "res://assets/art/portraits/bruno.png")
		assert_eq(panel._portrait.texture.get_size(), Vector2(320, 400))
		assert_true(panel._portrait.texture != StoryPanel.PORTRAITS["captain"])
	assert_true(seen, "existing authored Bruno speaker")
	assert_eq(
		StoryPanel.PORTRAITS["captain"].resource_path, "res://assets/art/portraits/captain.png"
	)
	panel.free()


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


func test_route_board_runs_ink_only_on_open_roads() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var board := RouteBoard.new()
	board.bind(db.story, profile, 1, db.story.start, "")
	var open := profile.unlocked(db.story)
	assert_true(not open.is_empty())
	for id: String in board._open:
		assert_eq(board._open[id], id in open, id)
	assert_eq(board.get_child_count(), board._points.size())
	var plaque := board.get_child(0) as Button
	assert_true(plaque.get_theme_stylebox("normal") is StyleBoxFlat)
	board.free()


func test_the_title_painting_lights_windows_and_flies_its_pennant() -> void:
	var backdrop := TitleBackdrop.new()
	backdrop.size = Vector2(1600, 900)
	var flag: TitleFlag = backdrop._flag
	var lights: TitleLife = backdrop._lights
	assert_true(lights.material is CanvasItemMaterial)
	backdrop._landscape_path = ""
	var painted := backdrop._place_landscape(Rect2(Vector2.ZERO, backdrop.size))
	if painted:
		assert_true(backdrop._desktop_art)
		assert_true(backdrop._art.is_equal_approx(Rect2(0, 0, 1600, 900)))
		flag.show_over(backdrop._landscape, backdrop._art, 2.0)
		assert_true(flag.position.is_equal_approx(TitleLife.PENNANT.position * Vector2(1600, 900)))
	for pane in TitleLife.WINDOWS:
		assert_true(Rect2(0, 0, 1, 1).has_point(pane.position))
	backdrop.scenery = false
	assert_true(not backdrop._desktop_art)
	backdrop.free()
