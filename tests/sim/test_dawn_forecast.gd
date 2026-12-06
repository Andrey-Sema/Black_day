extends TestCase
## The dawn forecast on the campaign panel (0.18.0) names the same income, upkeep and food that
## the next dawn books in the ledger.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_forecast_matches_what_dawn_books() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.build(db, "tenement"), "")
	state.phase = CampaignState.Phase.NIGHT
	state.earn("loot", 900)
	var income := DawnForecast.income(state)
	var upkeep := DawnForecast.upkeep(state)
	var food := DawnForecast.food(state)
	assert_true(income > 0 and upkeep > 0 and food > 0, "%d %d %d" % [income, upkeep, food])
	var before := state.ledger.entries.size()
	assert_true(state.advance())
	var booked: Dictionary[String, int] = {}
	for entry: Dictionary in state.ledger.entries.slice(before):
		booked[str(entry["reason"])] = (
			booked.get(str(entry["reason"]), 0) + DataConvert.to_int(entry["amount"])
		)
	assert_eq(booked.get("income", 0), income)
	assert_eq(booked.get("upkeep", 0), -upkeep)
	assert_eq(booked.get("food", 0), -food)
	var line := DawnForecast.line(state)
	assert_true(str(line[0]).contains("%d"), "a translatable template with arguments")


func test_the_forecast_counts_reopened_buildings_and_new_townsfolk() -> void:
	var state := CampaignState.start(db, 88, 0, 0)
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.build(db, "tenement"), "")
	state.idle_buildings["market"] = state.day
	state.idle_buildings["tenement"] = state.day
	var values: Array = DawnForecast.line(state)[1]
	assert_eq(
		values[0], state.economy.income + state.economy.tenement_daily + state.economy.market_income
	)
	assert_true(DataConvert.to_int(values[2]) > TownLife.food_cost(state))
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(TownLife.food_cost(state), values[2])
