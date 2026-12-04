extends TestCase
## Story scenes of 3-10 days (0.19.0): the enemy builds up to the scene's climax, and every
## day past the third still has its garrison and its save.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_long_scene_builds_up_to_its_climax() -> void:
	var id := db.story.order[3]
	var row := db.story.nodes[id]
	var state := CampaignState.start(db, 5, 0, 0)
	state.story_id = id
	state.duration = 6
	var director := db.rules.director
	var pressures: Array[int] = []
	for day in range(1, 7):
		state.day = day
		var settings: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
		pressures.append(DataConvert.to_int(settings["pressure"]))
	var full := (
		DataConvert.to_int(row["budget"])
		* director.by_challenge(director.challenge_budget_percent, state.challenge)
		/ 100
	)
	assert_eq(pressures[5], full, "the last day brings the whole mission")
	assert_true(pressures[0] <= full * director.scene_first_day_percent / 100 + 1)
	for day in range(1, 6):
		assert_true(
			pressures[day] > pressures[day - 1], "day %d is harder: %s" % [day + 1, pressures]
		)
	state.duration = 1
	state.day = 1
	assert_eq(CampaignBattle.scene_share(director, state), 100, "a one-day scene is all climax")


func test_a_long_scene_fields_its_garrison_after_day_three() -> void:
	var id := db.story.order[3]
	var row := db.story.nodes[id]
	var state := CampaignState.start(db, 5, 0, 0)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	assert_true(state.duration >= 5, "%s lasts %d days" % [id, state.duration])
	for day in range(1, state.duration + 1):
		state.day = day
		state.roster[0]["fit"] = 1
		state.roster[0]["wounded"] = [day + 2]  # back two days on
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var defenders := 0
		for unit in world.units:
			if unit.team == 0:
				defenders += 1
		assert_true(defenders > 0, "day %d has a garrison" % day)
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(copy != null and copy.day == day, "day %d saves and loads" % day)
