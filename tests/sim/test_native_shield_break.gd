extends TestCase


func test_native_scout_matches_the_first_join_and_respects_the_one_time_gate() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(&"NativeSiegeSession"):
		return
	var scout := ClassDB.instantiate(&"NativeSiegeSession") as RefCounted
	if scout == null or DataConvert.to_int(scout.call(&"owner_version")) < 23:
		return
	assert_true(scout.has_method(&"shield_break_pair"), "current native scout was not built")
	if not scout.has_method(&"shield_break_pair"):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.commander_replay(71, AssaultDirector.Difficulty.RECRUIT, 0)
	var world := BattleSetup.from_replay(db, replay)
	world.step()
	var works := world.siege.works
	var director := world.commander
	var x := works.fortress.x + 480.0
	var y := world.bounds.position.y + 210.0
	var length := db.siege.number("field_wall_length")
	assert_true(works.build_wall(Vector2(x, y), false) != null)
	assert_true(works.build_wall(Vector2(x + 154.0, y + length * 2.0), false) != null)
	assert_eq(ShieldBreak.native_pair(works, director, scout), ShieldBreak.PAIR_NONE)
	assert_true(works.build_wall(Vector2(x, y + length), false) != null)
	assert_eq(ShieldBreak.native_pair(works, director, scout), 2)
	var lane := ShieldBreak._line_lane(works)
	assert_eq(ShieldBreak._scouted_lane(works, director, scout), lane)
	assert_eq(
		ShieldBreak.native_placement(world, director, lane, scout),
		ShieldBreak._reference_placement(world, director, lane, false)
	)
	# Unlike the pure kernel fixture, this executes an actual director tick using the
	# native scout bridge and checks the real simulation roster and gold counters.
	var machines := world.siege.machines.size()
	var squads := world.squads.size()
	var paid := director.spent
	var paid_west := director.west_spent
	world.step()
	assert_true(director.shield_break_fired)
	assert_eq(world.siege.machines.size(), machines + 3)
	assert_eq(world.squads.size(), squads + 1)
	assert_eq(world.squads.back().def.id, &"sapper")
	assert_eq(director.spent, paid)
	assert_eq(director.west_spent, paid_west)
	assert_eq(ShieldBreak.native_pair(works, director, scout), ShieldBreak.PAIR_NONE)
	for tick in 20:
		world.step()
	assert_eq(world.siege.machines.size(), machines + 3)
	assert_eq(director.spent, paid)


func test_native_placement_matches_the_western_entry_at_the_map_edge() -> void:
	var scout := ShieldBreak._native_scout()
	if scout == null or DataConvert.to_int(scout.call(&"owner_version")) < 23:
		return
	assert_true(scout.has_method(&"shield_break_placement"))
	if not scout.has_method(&"shield_break_placement"):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 71, 0, 0)
	state.story_id = db.story.start
	StoryAssault.bind_state(state, db)
	state.fort["west_field"] = true
	state.fort[CampaignFort.WEST_MARCH] = true
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var ring := world.siege.fortress.ring
	assert_true(ring != null)
	if ring == null:
		return
	var lane := ring.rear_sections()[0]
	assert_eq(
		ShieldBreak.native_placement(world, world.commander, lane, scout),
		ShieldBreak._reference_placement(world, world.commander, lane, true)
	)
