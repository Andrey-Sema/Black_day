extends TestCase
## Act 1 is the whole campaign (0.29.0): twelve scenes, two endings.

const PHASE := CampaignState.Phase


func test_act_one_supplies_twelve_unique_scenes_and_seven_route_steps() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	assert_eq(db.story.order.size(), StoryCatalog.MISSION_COUNT)
	assert_eq(db.story.act_opponents.size(), StoryCatalog.ACT_COUNT)
	var attacks := 0
	var defenses := 0
	var positions: Dictionary[String, bool] = {}
	for id in db.story.order:
		var scene := db.story.nodes[id]
		var at: Array = scene["at"]
		var key := str([scene["act"], at[0], at[1]])
		assert_false(positions.has(key), id)
		positions[key] = true
		assert_true(db.story.stages.has(id), id)
		attacks += int(db.story.is_assault(id))
		defenses += int(not db.story.is_assault(id))
	assert_eq([attacks, defenses], [5, 7])
	assert_eq(db.story.stages[db.story.finale], StoryCatalog.ROUTE_DEPTH_COUNT - 1)
	for ending: String in ["bellfoundry", "oak_barrier"]:
		assert_true(db.story.next_after(ending).is_empty(), ending)
		assert_true(db.story.finished(PackedStringArray([ending])), ending)
	assert_false(db.story.finished(PackedStringArray(["raven_keep", "pale_bridge"])))


func test_last_day_budget_scales_with_challenge_without_a_second_night_purse() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 8, 2, 0)
	state.story_id = db.story.finale
	state.duration = 10
	state.day = 10
	state.challenge = 1
	state.phase = PHASE.ASSAULT
	var stats: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(stats["story_budget"]), 23750)
	assert_eq(DataConvert.to_int(stats["story_budget_limit"]), 140000)
	state.challenge = 0
	var ordinary: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(ordinary["story_budget"]), 19000)


func test_act_one_has_its_painted_map_with_all_twelve_clickable_pins() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var board := RouteBoard.new()
	var profile := StoryProfile.new()
	board.bind(db.story, profile, 1, db.story.finale, "")
	assert_eq(board.get_child_count(), 12)
	assert_true(board._points.has(db.story.finale))
	assert_true(board._map_texture != null)
	board.free()
