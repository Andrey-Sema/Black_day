extends TestCase

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_forecast_uses_all_four_exact_thresholds_and_no_rate_is_unknown() -> void:
	var rules := _db.rules.economy
	var ticks := SimWorld.TICK_RATE
	var rate := Vector2i(10, 10 * ticks)  # one powder per second
	assert_eq(PowderForecast.estimate(130, 100 * ticks, rate, rules).x, PowderForecast.Status.SAFE)
	assert_eq(PowderForecast.estimate(129, 100 * ticks, rate, rules).x, PowderForecast.Status.TIGHT)
	assert_eq(PowderForecast.estimate(90, 100 * ticks, rate, rules).x, PowderForecast.Status.TIGHT)
	assert_eq(PowderForecast.estimate(89, 100 * ticks, rate, rules).x, PowderForecast.Status.LOW)
	assert_eq(PowderForecast.estimate(40, 100 * ticks, rate, rules).x, PowderForecast.Status.LOW)
	assert_eq(
		PowderForecast.estimate(39, 100 * ticks, rate, rules).x, PowderForecast.Status.CRITICAL
	)
	assert_eq(PowderForecast.estimate(0, 100 * ticks, rate, rules).y, 0)
	assert_eq(
		PowderForecast.estimate(100, 100 * ticks, Vector2i.ZERO, rules).x,
		PowderForecast.Status.UNKNOWN
	)


func test_ranked_store_is_one_building_and_stock_and_sample_survive_a_checkpoint() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	assert_eq(state.building_count("warehouse"), 1)
	assert_eq(state.powder_cap(), 500)
	assert_eq(state.building_price("warehouse"), 185)
	var old_powder := state.powder
	var old_gold := state.gold
	var old_location: Variant = state.fort.get("powder_site")
	assert_eq(state.build(_db, "warehouse"), "")
	assert_eq(state.powder_cap(), 1000)
	assert_eq(state.gold, old_gold - 185)
	assert_eq(state.powder, old_powder, "an upgrade does not buy powder")
	assert_eq(state.fort.get("powder_site"), old_location)
	assert_true(not state.can_build("warehouse"))
	state.powder = 780
	state.powder_assault_sample = Vector2i(50, 20 * SimWorld.TICK_RATE)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	assert_eq(loaded.building_count("warehouse"), 2)
	assert_eq(loaded.powder, 780)
	assert_eq(loaded.powder_assault_sample, state.powder_assault_sample)
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(loaded, _db))
	assert_eq(world.supplies.powder, 780)
	assert_eq(PowderForecast.campaign(loaded, world).y, 312 * SimWorld.TICK_RATE)


func test_live_forecast_uses_the_siege_clock_and_does_not_count_a_ruined_store_as_shots() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	world.tick = 20 * SimWorld.TICK_RATE
	world.siege.assault_end = 100 * SimWorld.TICK_RATE
	world.supplies.powder = 160
	assert_true(world.supplies.spend_powder(40))
	assert_false(world.supplies.spend_powder(999))
	var forecast := PowderForecast.campaign(state, world)
	assert_eq(forecast.x, PowderForecast.Status.LOW)
	assert_eq(forecast.y, 60 * SimWorld.TICK_RATE)
	world.supplies.lose_warehouse()
	assert_eq(world.supplies.powder_spent, 40)
	assert_eq(PowderForecast.campaign(state, world).x, PowderForecast.Status.CRITICAL)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.powder_assault_sample, Vector2i(40, 20 * SimWorld.TICK_RATE))
	assert_eq(state.powder_cap(), state.economy.base_powder)
	assert_eq(state.building_price("warehouse"), 92)
	assert_eq(state.build(_db, "warehouse"), "")
	assert_eq(state.powder_cap(), 500)


func test_outlook_shows_the_measured_alert_and_does_not_use_assault_rate_for_raids() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	state.powder_assault_sample = Vector2i(40, 20 * SimWorld.TICK_RATE)
	state.phase = CampaignState.Phase.RAID
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var outlook := PowderOutlook.new()
	outlook.refresh(state, world)
	assert_eq(outlook.text, str(TranslationServer.translate("Powder outlook: no firing data yet")))
	state.powder_raid_sample = Vector2i(100, SimWorld.TICK_RATE)
	outlook.refresh(state, world)
	assert_true(outlook.visible)
	assert_eq(outlook.get_theme_color("font_color"), Color("ff8279"))
	state.phase = CampaignState.Phase.NIGHT
	outlook.refresh(state, world)
	assert_false(outlook.visible)
	outlook.free()
