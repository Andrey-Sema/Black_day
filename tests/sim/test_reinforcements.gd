extends TestCase
## Campaign rhythm of 0.19.0: in the hard mode "Reinforcements are near" brings free squads
## (tier 3 foot on day tier_day, tier 4 riders on day upper_tier_day) instead of barring the
## higher tiers, and every even night brings a raid.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_hard_mode_reinforcements_join_for_free() -> void:
	var state := CampaignState.start(db, 5, AssaultDirector.Difficulty.OATHBOUND, 0)
	assert_true(CampaignEvents.hard(state))
	assert_false(CampaignEvents.reinforcement_banner(state).is_empty(), "the banner announces it")
	var rules := state.event_rules
	var gold := state.gold
	var riders := 0
	for day in range(2, rules.upper_tier_day + 1):
		var before := state.roster.size()
		state.phase = CampaignState.Phase.NIGHT
		assert_true(state.advance())
		var spent := state.gold
		var notice := CampaignEvents.arrive(state, db)
		var expected: Dictionary[String, int] = {}
		if day == rules.tier_day:
			expected = rules.reinforcements
		elif day == rules.upper_tier_day:
			expected = rules.upper_reinforcements
		var count := 0
		for kind: String in expected:
			count += expected[kind]
		assert_eq(state.roster.size() - before, count, "day %d" % day)
		assert_eq(state.gold, spent, "reinforcements are free")
		assert_eq(notice.is_empty(), count == 0)
		if day == rules.upper_tier_day:
			for squad: Dictionary in state.roster.slice(before):
				var def := db.get_unit(StringName(str(squad["kind"])))
				assert_true(def.has_tag(&"cavalry"), "the second reinforcement rides")
				assert_eq(def.tier, 4)
				riders += 1
	assert_true(riders > 0)
	assert_true(CampaignEvents.reinforcement_banner(state).is_empty(), "nothing more to come")
	assert_true(gold > 0)


func test_reinforcement_kinds_are_real_units_of_their_tiers() -> void:
	var rules := db.rules.events
	for kind: String in rules.reinforcements:
		assert_true(db.has_unit(StringName(kind)), kind)
		assert_eq(db.get_unit(StringName(kind)).tier, 3, kind)
	for kind: String in rules.upper_reinforcements:
		assert_true(db.has_unit(StringName(kind)), kind)
		assert_eq(db.get_unit(StringName(kind)).tier, 4, kind)


func test_no_free_squads_outside_the_hard_mode_or_after_the_first_scene() -> void:
	var state := CampaignState.start(db, 5, AssaultDirector.Difficulty.RECRUIT, 0)
	state.day = db.rules.events.tier_day
	assert_true(CampaignEvents.arrivals(state).is_empty())
	var hard := CampaignState.start(db, 5, AssaultDirector.Difficulty.OATHBOUND, 0)
	hard.day = db.rules.events.tier_day
	hard.days_before = 1
	assert_true(CampaignEvents.arrivals(hard).is_empty())


func test_every_even_night_brings_a_raid() -> void:
	var state := CampaignState.start(db, 5, AssaultDirector.Difficulty.RECRUIT, 0)
	state.duration = 6
	for day in range(1, 7):
		state.day = day
		state.raided = false
		assert_eq(CampaignBattle.raid_due(state), day % 2 == 0 and day < 6, "day %d" % day)
