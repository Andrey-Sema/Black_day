extends TestCase
## The actual scripted Act I route must hold Salt Road's second day with the C++ owner.
const Play = preload("res://tools/act1_play.gd")
const DefenseBot = preload("res://tools/act1_defense_bot.gd")


func test_salt_road_holds_the_second_day_on_cpp() -> void:
	if OS.get_cmdline_user_args().has("--no-native"):
		return
	if not NativeBridge.enabled or not NativeBridge.available():
		fail("Salt Road day two requires the native extension")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var story := player._story_from_predecessor("salt_road")
	var state := story.prepare(db, "salt_road")
	assert_true(state != null, "start Salt Road from its real predecessor")
	if state == null:
		return
	var scene := Play.Scene.new()
	var first := player._day(state, scene)
	assert_eq(first, "", "day one must finish on the native owner")
	if not first.is_empty():
		return
	assert_eq(state.day, 2)
	var before := scene.battles
	DefenseBot.CampaignDay.prepare(db, state)
	var second := player._battle(state, false, scene)
	assert_eq(second, "", "day two must finish, validate and replay: %s" % second)
	if not second.is_empty():
		return
	assert_true(scene.battles > before, "the C++ day-two battle was settled")
	assert_eq(state.phase, CampaignState.Phase.NIGHT)


func test_native_wave_forecast_does_not_spend_the_real_campaign() -> void:
	if OS.get_cmdline_user_args().has("--no-native"):
		return
	if not NativeBridge.enabled or not NativeBridge.available():
		fail("Salt Road forecast requires the native extension")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	assert_true(db.rules.errors.is_empty(), "rules catalog remains valid")
	var player := Play.new(db)
	var story := player._story_from_predecessor("salt_road")
	var state := story.prepare(db, "salt_road")
	var first := player._day(state, Play.Scene.new())
	assert_eq(first, "", "reach the real second morning")
	if not first.is_empty():
		return
	var before := CampaignCodec.encode(state)
	var forecast := DefenseBot.CampaignDay._assess(db, state)
	assert_false(forecast.is_empty(), "forecast the first native wave")
	if forecast.is_empty():
		return
	assert_true(DataConvert.to_int(forecast["enemy_melee"]) > 0, "enemy melee")
	assert_true(DataConvert.to_int(forecast["enemy_ranged"]) > 0, "enemy ranged")
	assert_true(DataConvert.to_int(forecast["friendly_melee"]) > 0, "friendly melee")
	assert_true(DataConvert.to_int(forecast["friendly_ranged"]) >= 0, "friendly ranged count")
	assert_true(DataConvert.to_int(forecast["towers"]) > 0, "standing towers")
	assert_eq(before, CampaignCodec.encode(state), "forecast must not mutate campaign or gold")


func test_bot_tuning_has_checked_ranges() -> void:
	var text := FileAccess.get_file_as_string(RulesCatalog.PATH)
	var data: Dictionary = DataConvert.parse_json(text)
	var settings: Dictionary = data["act1_bot"]
	settings["reserve_gold"] = -1
	var rules := RulesCatalog.parse(JSON.stringify(data), SimWorld.TICK_RATE)
	assert_false(rules.errors.is_empty(), "negative bot reserve must fail validation")


func test_reserve_hiring_reaches_target_and_respects_ledger() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var story := player._story_from_predecessor("salt_road")
	var state := story.prepare(db, "salt_road")
	var initial := DefenseBot.CampaignDay._reserves(db, state)
	db.rules.act1_bot.min_reserves = initial + 2
	DefenseBot.CampaignDay._fill_reserves(db, state)
	assert_eq(DefenseBot.CampaignDay._reserves(db, state), initial + 2)
	var errors := state.ledger.audit(
		state.economy, state.gold, state.day, state.progress_rules, state.expedition_limit
	)
	assert_true(errors.is_empty(), "hiring spends via the campaign ledger")


func test_reserve_hiring_stops_if_all_gold_is_reserved() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var story := player._story_from_predecessor("salt_road")
	var state := story.prepare(db, "salt_road")
	var initial := DefenseBot.CampaignDay._reserves(db, state)
	var gold := state.gold
	db.rules.act1_bot.min_reserves = initial + 2
	db.rules.act1_bot.reserve_gold = gold
	DefenseBot.CampaignDay._fill_reserves(db, state)
	assert_eq(DefenseBot.CampaignDay._reserves(db, state), initial)
	assert_eq(state.gold, gold)


func test_reserve_hiring_stops_when_barracks_are_full() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var player := Play.new(db)
	var story := player._story_from_predecessor("salt_road")
	var state := story.prepare(db, "salt_road")
	db.rules.act1_bot.min_reserves = 20
	db.rules.act1_bot.reserve_gold = 0
	DefenseBot.CampaignDay._fill_reserves(db, state)
	assert_eq(state.roster.size(), state.squad_cap(), "stop at actual campaign capacity")
	assert_true(DefenseBot.CampaignDay._reserves(db, state) < db.rules.act1_bot.min_reserves)
	assert_true(
		state.ledger.audit(state.economy, state.gold, state.day, state.progress_rules).is_empty()
	)
