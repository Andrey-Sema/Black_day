extends TestCase

const PHASE := CampaignState.Phase


func test_nine_acts_supply_eighty_unique_scenes_and_fifty_two_route_steps() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.is_valid())
	assert_eq(db.story.order.size(), 80)
	assert_eq(db.story.act_opponents.size(), 9)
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
	assert_eq([attacks, defenses], [28, 52])
	assert_eq(db.story.stages["last_ember"], 25)
	assert_eq(db.story.stages[db.story.finale], 51)


func test_legacy_route_checkpoint_opens_the_new_act_without_resetting_the_castle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	while not profile.completed.has("last_ember"):
		var unlocked := profile.unlocked(db.story)
		assert_false(unlocked.is_empty())
		if unlocked.is_empty():
			return
		var state := profile.prepare(db, unlocked[0])
		assert_true(state != null)
		if state == null:
			return
		state.day = state.duration
		state.phase = PHASE.VICTORY
		assert_true(profile.record_victory(db))
	var saved := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(saved != null)
	if saved == null:
		return
	assert_eq(saved.unlocked(db.story), PackedStringArray(["tarn_bridge"]))
	var next := saved.prepare(db, "tarn_bridge")
	assert_true(next != null)
	if next == null:
		return
	assert_eq(next.days_before, 26)
	assert_true(next.gold >= db.rules.economy.story_base_gold + 4500)
	assert_empty(next.audit())
	assert_true(saved.verified)


func test_new_act_worlds_boot_in_the_right_role_and_keep_signed_treasuries() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var examples := [
		"tarn_bridge",
		"iron_toll",
		"fen_lantern",
		"chalk_convent",
		"saltbreak_pier",
		"watch_of_brine",
		"dawn_outwork",
		"silent_forge"
	]
	for id: String in examples:
		var state := CampaignState.start(db, 123, 2, 0)
		state.story_id = id
		var row := db.story.nodes[id]
		var act := DataConvert.to_int(row["act"])
		state.duration = DataConvert.to_int(row["days"])
		StoryAssault.bind_state(state, db)
		var defending := not db.story.is_assault(id)
		if defending:
			var grant := db.rules.director.story_defense_grant[act - 1]
			state.open_balance("carry", state.economy.story_base_gold + grant)
		else:
			StoryAssault.fund(state, db)
		assert_empty(state.audit(), id)
		var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(saved != null, id)
		if saved == null:
			continue
		assert_eq(saved.gold, state.gold, id)
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(saved, db))
		assert_eq(world.attacker_controlled, not defending, id)
		assert_eq(world.get_winner(), SimWorld.NO_WINNER, id)
		assert_true(world.assault_player != null if not defending else world.front != null, id)
		assert_empty(world.validate(), id)


func test_late_budget_reaches_the_ceiling_without_a_second_night_purse() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 8, 2, 0)
	state.story_id = db.story.finale
	state.duration = 10
	state.day = 10
	state.challenge = 1
	state.phase = PHASE.ASSAULT
	var stats: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(stats["story_budget"]), 140000)
	assert_eq(DataConvert.to_int(stats["story_budget_limit"]), 140000)
	state.challenge = 0
	var ordinary: Dictionary = CampaignBattle.scenario(state, db).setup["campaign"]
	assert_eq(DataConvert.to_int(ordinary["story_budget"]), 112000)


func test_last_act_falls_back_to_the_route_atlas_with_all_nine_clickable_pins() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var board := RouteBoard.new()
	var profile := StoryProfile.new()
	board.bind(db.story, profile, 9, "dawn_citadel", "")
	assert_eq(board.get_child_count(), 9)
	assert_true(board._points.has("dawn_citadel"))
	assert_true(board._map_texture == null)
	board.free()
