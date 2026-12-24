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
	assert_eq(state.powder_cap(), 1500)
	assert_eq(state.building_price("warehouse"), 185)
	var old_powder := state.powder
	var old_gold := state.gold
	var old_location: Variant = state.fort.get("powder_site")
	assert_eq(state.build(_db, "warehouse"), "")
	assert_eq(state.powder_cap(), 3000)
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


func test_assault_measurement_excludes_lost_stock_and_is_kept_for_dawn() -> void:
	var state := CampaignState.start(_db, 77, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	world.tick = 20 * SimWorld.TICK_RATE
	world.siege.assault_end = 100 * SimWorld.TICK_RATE
	world.supplies.powder = 160
	assert_true(world.supplies.spend_powder(40))
	assert_false(world.supplies.spend_powder(999))
	assert_eq(PowderForecast.campaign(state, world).x, PowderForecast.Status.UNKNOWN)
	world.supplies.lose_warehouse()
	assert_eq(world.supplies.powder_spent, 40)
	assert_eq(PowderForecast.measure(world), Vector2i(40, 20 * SimWorld.TICK_RATE))
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.powder_assault_sample, Vector2i(40, 20 * SimWorld.TICK_RATE))
	assert_eq(state.powder_cap(), state.economy.base_powder)
	assert_eq(state.building_price("warehouse"), 92)
	assert_eq(state.build(_db, "warehouse"), "")
	assert_eq(state.powder_cap(), 1500)


func test_outlook_is_frozen_after_morning_and_updates_the_next_day() -> void:
	var state := CampaignState.start(_db, 77, 2, 0)
	state.powder = 80
	state.powder_assault_sample = Vector2i(40, 20 * SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	world.siege.assault_end = 100 * SimWorld.TICK_RATE
	var outlook := PowderOutlook.new()
	outlook.refresh(state, world)
	assert_true(outlook.visible)
	assert_eq(outlook._forecast, Vector2i(PowderForecast.Status.LOW, 40 * SimWorld.TICK_RATE))
	var caption := outlook.text
	state.powder = 160
	world.siege.assault_end = 20 * SimWorld.TICK_RATE
	outlook.refresh(state, world)
	assert_eq(outlook.text, caption, "a rebuild or purchase does not recalculate the morning")
	for phase: CampaignState.Phase in [
		CampaignState.Phase.ASSAULT, CampaignState.Phase.NIGHT, CampaignState.Phase.RAID
	]:
		state.phase = phase
		outlook.refresh(state, world)
		assert_false(outlook.visible, "there is no live alarm")
		assert_eq(PowderForecast.campaign(state, world).x, PowderForecast.Status.UNKNOWN)
	state.phase = CampaignState.Phase.MORNING
	state.day = 2
	state.powder_assault_sample = Vector2i(20, 20 * SimWorld.TICK_RATE)
	state.powder_raid_sample = Vector2i(100, SimWorld.TICK_RATE)
	world.siege.assault_end = 100 * SimWorld.TICK_RATE
	outlook.refresh(state, world)
	assert_true(outlook.visible)
	assert_eq(outlook._forecast, Vector2i(PowderForecast.Status.SAFE, 160 * SimWorld.TICK_RATE))
	assert_true(outlook.text != caption)
	outlook.free()


func test_outlook_does_not_reuse_another_campaigns_same_day_estimate() -> void:
	var a := CampaignState.start(_db, 77, 1, 0)
	var b := CampaignState.start(_db, 78, 1, 0)
	var outlook := PowderOutlook.new()
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(a, _db))
	outlook.refresh(a, world)
	assert_eq(outlook._forecast.x, PowderForecast.Status.UNKNOWN)
	b.powder = 500
	b.powder_assault_sample = Vector2i(10, 10 * SimWorld.TICK_RATE)
	world = BattleSetup.from_replay(_db, CampaignBattle.scenario(b, _db))
	outlook.refresh(b, world)
	assert_eq(outlook._forecast.y, 500 * SimWorld.TICK_RATE)
	outlook.free()
