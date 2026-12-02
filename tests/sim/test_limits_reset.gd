extends TestCase
## "Reset all limits!" (LimitsReset): a rare new day that mends the whole keep and fills every
## squad; 7% a day, 3% in the hard mode, doubled once after more than 12 quiet days.

var db := GameDB.load_default(SimWorld.TICK_RATE)


func test_the_chance_follows_the_difficulty_and_doubles_after_a_long_drought() -> void:
	var rules := db.rules.events
	var state := CampaignState.start(db, 3, AssaultDirector.Difficulty.VETERAN, 0)
	assert_eq(LimitsReset.chance(state), rules.limits_reset_chance)
	assert_eq(rules.limits_reset_chance, 700, "7% on the normal difficulty")
	state.limits_quiet = rules.limits_reset_drought_days
	assert_eq(LimitsReset.chance(state), 700, "twelve quiet days: not yet")
	state.limits_quiet = rules.limits_reset_drought_days + 1
	assert_eq(LimitsReset.chance(state), 1400, "more than twelve: doubled")
	state.limits_quiet = 40
	assert_eq(LimitsReset.chance(state), 1400, "doubled once, not again")
	var hard := CampaignState.start(db, 3, AssaultDirector.Difficulty.OATHBOUND, 0)
	assert_eq(LimitsReset.chance(hard), 300, "3% in the hard mode")
	hard.limits_quiet = 13
	assert_eq(LimitsReset.chance(hard), 600)


func test_about_one_day_in_fourteen_resets_the_limits() -> void:
	var hits := 0
	var tries := 3000
	for seed_id in tries:
		var state := CampaignState.start(db, seed_id, AssaultDirector.Difficulty.VETERAN, 0)
		state.day = 2
		if LimitsReset.dawn(state, db):
			hits += 1
			assert_eq(state.limits_quiet, 0)
			assert_true(state.limits_reset)
		else:
			assert_eq(state.limits_quiet, 1)
	var share := float(hits) / tries
	assert_true(share > 0.055 and share < 0.085, "share %.3f" % share)


func test_the_roll_is_the_campaigns_own_and_repeats() -> void:
	var first := CampaignState.start(db, 77, 1, 0)
	var again := CampaignState.start(db, 77, 1, 0)
	for day in range(2, 30):
		first.day = day
		again.day = day
		assert_eq(LimitsReset.dawn(first, db), LimitsReset.dawn(again, db), "day %d" % day)
	assert_eq(first.limits_quiet, again.limits_quiet)


func test_a_reset_mends_the_keep_and_fills_every_squad() -> void:
	var state := CampaignState.start(db, 5, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for section in world.siege.fortress.segments:
		section.hp = maxi(1, section.max_hp / 3)
	state.fort = CampaignFort.snapshot(world.siege)
	var squad := state.roster[0]
	var full := db.get_unit(StringName(str(squad["kind"]))).squad_size
	squad["fit"] = 1
	squad["wounded"] = [state.day + 2]
	state.gate_broken = true
	state.idle_buildings["market"] = state.day + 1
	LimitsReset.restore(state, db)
	assert_eq(DataConvert.to_int(squad["fit"]), full, "full strength")
	assert_true((squad["wounded"] as Array).is_empty(), "the wounded are back")
	assert_false(state.gate_broken)
	assert_true(state.idle_buildings.is_empty())
	assert_true(state.summary.begins_with("Reset all limits!"), state.summary)
	var mended := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for section in mended.siege.fortress.segments:
		assert_eq(section.hp, section.max_hp, "every wall section whole")
	assert_true(state.check_integrity(), "no gold changed hands")


func test_the_quiet_days_are_saved_with_the_campaign() -> void:
	var state := CampaignState.start(db, 8, 1, 0)
	state.limits_quiet = 11
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_eq(copy.limits_quiet, 11)
