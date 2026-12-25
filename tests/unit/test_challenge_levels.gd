extends TestCase
## The three levels of the story: the player's purse, the enemy's gold, misfortunes, and the
## terms a scene may set for its battle (clock, gap between waves, hidden purse).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_first_battle_gives_each_level_its_gold() -> void:
	var gold: Array[int] = []
	for challenge: int in [-1, 0, 1]:
		var state := StoryProfile.new().prepare(db, db.story.start)
		ChallengeLevel.choose(state, challenge)
		gold.append(state.gold)
		assert_true(state.audit().is_empty(), "the ledger takes the level: %s" % [state.audit()])
		assert_true(OptionRows.CHALLENGE_HINT.contains("%d gold" % state.gold))
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(copy != null and copy.verified and copy.gold == state.gold)
	assert_eq(gold, [8000, 6500, 6000] as Array[int])


func test_a_later_scene_never_cuts_carried_savings() -> void:
	var base := db.rules.economy.story_base_gold
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.open_balance("carry", base + 5000)
	state.earn("stores", 100)
	ChallengeLevel.choose(state, 0)
	assert_eq(state.gold, db.rules.economy.by_challenge(base, 0) + 5100)
	assert_true(state.audit().is_empty())


func test_medium_brings_a_fifth_more_than_easy() -> void:
	var share := db.rules.director.challenge_budget_percent
	assert_eq(share[1] * 100, share[0] * 120)
	assert_true(
		OptionRows.CHALLENGE_HINT.contains("%d%% more, two" % (share[2] * 100 / share[0] - 100))
	)


func test_misfortunes_are_rarer_on_easy() -> void:
	var easy := _world({}, -1).siege.incidents
	var medium := _world({}, 0).siege.incidents
	assert_true(easy.traitor_chance() < medium.traitor_chance())
	assert_true(easy.sabotage_chance() < medium.sabotage_chance())


func test_a_scene_sets_its_clock_and_the_gap_between_waves() -> void:
	var world := _world({"clock": 1200, "wave_gap": 90}, 0)
	assert_eq(world.siege.assault_end, 1200 * SimWorld.TICK_RATE, "exactly, on every level")
	assert_eq(world.commander.wave_gap_ticks, 90 * SimWorld.TICK_RATE)
	assert_eq(_world({}, 0).commander.wave_gap_ticks, db.rules.director.wave_interval_ticks)


func test_a_hidden_purse_is_told_by_the_doctrine_only() -> void:
	var world := _world({"hidden_purse": true}, 0)
	assert_true(UiText.wave(world.commander).contains(UiText.UNKNOWN_PURSE))
	assert_false(UiText.wave(world.commander).contains(str(world.commander.budget)))
	var told := _world({"hidden_purse": true}, 0, {"lies": 4})
	assert_true(UiText.wave(told.commander).contains(str(told.commander.budget)))
	assert_false(DoctrineText.describe(db.doctrine, "lies", 3).contains("%d"))


func test_wrong_terms_are_refused_with_the_catalog() -> void:
	var row := db.story.nodes[db.story.start]
	for terms: Dictionary in [{"clock": 1201}, {"clock": 5}, {"wave_gap": 1}, {"hidden_purse": 1}]:
		var bad := row.duplicate(true)
		bad.merge(terms)
		assert_false(db.story._valid_entry(bad, db), str(terms))


func _world(terms: Dictionary, challenge: int, doctrine := {}) -> SimWorld:
	db.story.nodes[db.story.start].merge(terms, true)
	var state := StoryProfile.new().prepare(db, db.story.start)
	ChallengeLevel.choose(state, challenge)
	state.doctrine = doctrine
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for key: String in terms:
		db.story.nodes[db.story.start].erase(key)
	return world
