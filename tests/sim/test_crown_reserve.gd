extends TestCase
## The quota belongs to one live defense, not a profile, a wave, a soldier or a front.
const CAP := EnemyNecronomicon.LIMIT_V1
const SAVE := "user://test-crown-reserve.json"
const ARRIVAL := "Crown Reserve! %d squads reinforce the enemy at section %d"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _day(mission: String, day: int = 1) -> CampaignState:
	var state := CampaignState.start(db, 25109, 0, 0)
	state.story_id = mission
	state.day = day
	state.duration = DataConvert.to_int(db.story.nodes[mission]["days"])
	StoryAssault.bind_state(state, db)
	assert_true(CampaignBattle.begin(state, false))
	return state


func test_each_act_has_one_quota_shared_across_waves_and_fronts() -> void:
	var covered: Array[int] = []
	for id: String in db.story.order:
		var act := DataConvert.to_int(db.story.nodes[id]["act"])
		if db.story.is_assault(id) or act in covered:
			continue
		covered.append(act)
		var state := _day(id)
		state.fort["west_field"] = true
		var replay := CampaignBattle.scenario(state, db)
		var world := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
		var director := world.commander
		var cap := 3 if act <= 3 else (5 if act <= 6 else 6)
		assert_true(director.west_budget > 0)
		assert_eq(world.siege.crown_reserves_left, cap, id)
		var spent := director.spent
		var size := world.squads.size()
		for i in cap:
			director.waves = 1 + i / 2
			assert_eq(EnemyNecronomicon.reserve(world, director), 3)
			assert_eq(world.siege.crown_reserves_left, cap - i - 1)
		var before := world.checksum()
		assert_eq(EnemyNecronomicon.reserve(world, director), 0)
		assert_eq(world.checksum(), before, "no reinforcements, announcement or extra charge")
		assert_eq(world.squads.size(), size + cap * 3)
		assert_eq(director.spent, spent)
	covered.sort()
	assert_eq(covered, [1, 2, 3, 4, 5, 6, 7, 8, 9])


func test_an_empty_attempt_is_free_but_one_partial_arrival_is_one_event() -> void:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(_day(db.story.start), db))
	var roster := db.rules.stratagems.crown_reserve_squads
	roster.clear()
	roster["missing"] = 2
	var notices := world.siege.notices.size()
	assert_eq(EnemyNecronomicon.reserve(world, world.commander), 0)
	assert_eq(world.siege.crown_reserves_left, 3)
	assert_eq(world.siege.notices.size(), notices)
	roster["archer"] = 1
	assert_eq(EnemyNecronomicon.reserve(world, world.commander), 1)
	assert_eq(world.siege.crown_reserves_left, 2)
	var note: Array = world.siege.notices.back()
	assert_eq(note[0], ARRIVAL)
	assert_true(EnemyMercenaries.arrive(world, world.commander) > 0)
	assert_eq(world.siege.crown_reserves_left, 2)


func test_uncapped_and_legacy_recordings_do_not_opt_in_on_load() -> void:
	var replay := CampaignBattle.scenario(_day(db.story.start), db)
	assert_true(replay.setup.has(CAP))
	replay.setup.erase(CAP)
	var world := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_eq(world.siege.crown_reserves_left, -1)
	for i in 4:
		assert_eq(EnemyNecronomicon.reserve(world, world.commander), 3)
	replay.setup.erase(SideStats.TUNING_V2)
	var old := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	old.commander.waves = 1
	old.tick = db.rules.stratagems.necronomicon_period_ticks
	var size := old.squads.size()
	EnemyNecronomicon.update(old, old.commander)
	assert_eq(old.squads.size() - size, 5)
	assert_eq(old.siege.crown_reserves_left, -1)
	assert_true(old.siege.warning_log[-1].begins_with("Necronomicon!"))


func test_no_act_no_limit_and_no_event_added_to_attack_or_night() -> void:
	var raid := _day(db.story.start)
	raid.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(raid, true))
	var attack := _day("ridge_pass")
	StoryAssault.fund(attack, db)
	for replay: Replay in [
		BattleSetup.commander_replay(71, 1, 0),
		BattleSetup.endless_replay(71, 1, 0),
		CampaignBattle.scenario(CampaignState.start(db, 71, 0, 0), db),
		CampaignBattle.scenario(raid, db),
		CampaignBattle.scenario(attack, db)
	]:
		assert_false(replay.setup.has(CAP))
		var world := BattleSetup.from_replay(db, replay)
		assert_eq(world.siege.crown_reserves_left, -1)
		if world.assault_player != null:
			assert_true(world.commander == null)


func test_natural_rolls_pause_save_continue_and_next_day() -> void:
	# Seed 25246 rolls successes at 66, 132, 462 and 594 without changing the odds.
	var state := _day(db.story.start)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(world.rng_seed, 25246)
	var period := db.rules.stratagems.necronomicon_period_ticks
	assert_eq(period, 66)
	assert_near(db.rules.stratagems.necronomicon_chance, 0.033)
	for i in 2 * period:
		world.step()
	assert_eq(world.siege.crown_reserves_left, 1)
	var clock := FixedTicker.new(SimWorld.TICK_RATE)
	clock.paused = true
	for i in clock.advance(5.0):
		world.step()
	assert_eq(world.tick, 132)
	assert_eq(BattleSave.write(world, replay, 0, CampaignCodec.encode(state), "", SAVE), OK)
	var save := BattleSave.read(SAVE)
	BattleSave.remove(SAVE)
	assert_true(save != null)
	if save == null:
		return
	var resumed := BattleSetup.from_replay(db, save.replay)
	assert_true(save.fast_forward(resumed))
	assert_eq(resumed.siege.crown_reserves_left, 1)
	assert_eq(resumed.checksum(), world.checksum())
	for i in 7 * period:
		resumed.step()
		if resumed.tick == 462:
			assert_eq(resumed.siege.crown_reserves_left, 0)
	assert_eq(resumed.tick, 594)
	assert_true(EnemyNecronomicon.roll(resumed) < db.rules.stratagems.necronomicon_chance)
	assert_eq(resumed.siege.crown_reserves_left, 0)
	var notices := 0
	for message in resumed.siege.warning_log:
		notices += int(message.begins_with("Crown Reserve!"))
	assert_eq(notices, 3)
	assert_empty(resumed.validate())
	var next := BattleSetup.from_replay(db, CampaignBattle.scenario(_day(db.story.start, 2), db))
	assert_eq(next.siege.crown_reserves_left, 3)
