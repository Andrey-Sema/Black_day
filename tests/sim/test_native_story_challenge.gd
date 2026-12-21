extends TestCase
## Published Story choices change the purse and time, not the native authority.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const NativeReplay = preload("res://tools/act1_defense_replay.gd")
const Town = preload("res://src/sim/siege/siege_session_town.gd")


func test_paid_story_raven_admits_and_replays_after_first_wave() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var plain := StoryProfile.new().prepare(db, db.story.start)
	var story := StoryProfile.new().prepare(db, db.story.start)
	story.challenge = -1
	DefenseBot.CampaignDay.prepare(db, plain)
	DefenseBot.CampaignDay.prepare(db, story)
	var state := CampaignCodec.decode(CampaignCodec.encode(story), db, false, true)
	if (
		state == null
		or not CampaignBattle.begin(plain, false)
		or not CampaignBattle.begin(state, false)
	):
		fail("Both signed paid mornings must launch")
		return
	var baseline := BattleSetup.from_replay(db, CampaignBattle.scenario(plain, db))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_false(world.siege.works.buildings.is_empty())
	assert_eq(world.commander.difficulty, AssaultDirector.Difficulty.RECRUIT)
	assert_eq(world.commander.oaths, baseline.commander.oaths)
	assert_eq(world.commander.wave_count, baseline.commander.wave_count)
	assert_true(world.commander.budget < baseline.commander.budget)
	assert_true(world.siege.assault_end < baseline.siege.assault_end)
	assert_true(Town.challenge_fits(state, world))
	state.challenge = 1
	assert_false(Town.challenge_fits(state, world), "Unsupported Hard stays closed")
	state.challenge = -1
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 17110):
		fail("The prepared Story campaign must admit its first native wave")
		return
	var target := world.commander.next_wave + 2
	while world.tick < target and runner.live.stopped.is_empty():
		runner.start(mini(80, target - world.tick))
		runner.collect()
		if runner.last_tick_count <= 0:
			break
	assert_eq(world.tick, target)
	assert_eq(world.cpp_ticks, target)
	var enemy_deployed := world.squads.any(func(s: SimSquad) -> bool: return s.team == 1)
	assert_true(enemy_deployed, "The native owner must deploy enemies")
	assert_empty(world.validate())
	assert_eq(NativeReplay.verify(state, replay, world, 17111), "")


func test_raven_recruit_two_fronts_funds_a_real_second_lane() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.enemy_tactics = 1  # Same legal Adaptive option as the failing case.
	state.oaths |= AssaultDirector.Oath.DOUBLE_FRONT
	DefenseBot.CampaignDay.prepare(db, state)
	assert_empty(state.audit())
	if not CampaignBattle.begin(state, false):
		fail("Prepared Raven should start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var reference := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var oracle := SimRunner.new(reference, false)
	assert_eq(world.commander.oaths, 3)
	if not runner.begin_defense(state, 17113):
		fail("Raven reserve with its authored raid oath plus Two Fronts must admit")
		return
	var at := world.commander.next_wave + 1
	oracle.start(at)
	oracle.collect()
	runner.start(at)
	runner.collect()
	assert_true(runner.live.stopped.is_empty(), runner.live.stopped)
	assert_eq(world.cpp_ticks, at)
	assert_eq(world.commander.waves, 1)
	assert_eq(world.commander.main_section, reference.commander.main_section)
	assert_eq(world.commander.spent, reference.commander.spent)
	var expected := _paid_secondary_foot(reference)
	assert_eq(expected.size(), 2, "The reference really funded an alternate pack")
	assert_eq(_paid_secondary_foot(world), expected)
	assert_empty(world.validate())
	assert_eq(NativeReplay.verify(state, replay, world, 17114), "")


func _paid_secondary_foot(world: SimWorld) -> Array[String]:
	var rows: Array[String] = []
	var fort := world.siege.fortress
	var main := world.commander.main_section
	if main < 0 or main >= fort.segments.size():
		return rows
	for squad in world.squads:
		var lane := squad.assault_lane
		if (
			squad.team != 1
			or lane < 0
			or lane >= fort.segments.size()
			or lane == main
			or fort.west_section(lane)
			or squad.def.id not in [&"rondashier", &"crossbowman"]
		):
			continue
		var separation := absf(fort.segments[lane].center() - fort.segments[main].center())
		if separation >= AssaultDirector.MIN_FRONT_SEPARATION:
			rows.append("%s:%d:%d" % [squad.def.id, lane, squad.formation])
	rows.sort()
	return rows
