class_name DawnForecast
extends RefCounted
## What the next dawn brings to the treasury (0.18.0, a playtest: the player could not see
## where the gold comes from and goes): the day's income, the food the market sells and the
## garrison's upkeep. CampaignState.advance pays the same numbers; townsfolk taxes and ransoms
## vary with the night and are left out.


## Gold the keep earns at dawn: base income, the market and the tenements (halved in lean
## years), and the doctrines' treasury.
static func income(state: CampaignState, on_day: int = 0) -> int:
	var economy := state.economy
	var total := economy.income + (economy.market_income if state.working("market", on_day) else 0)
	total += (economy.tenement_daily * Settlement.paying_tenements(state, on_day))
	if state.has_trial(CampaignState.Trial.LEAN_YEARS):
		total /= 2
	return total


## Gold the garrison's upkeep costs at dawn.
static func upkeep(state: CampaignState) -> int:
	return Doctrine.discount(state, "upkeep_percent", state.roster.size() * state.economy.upkeep)


## Gold the market's food costs at dawn (none without a working market: the garrison goes
## hungry instead).
static func food(state: CampaignState) -> int:
	if not state.working("market", state.day + 1):
		return 0
	return TownLife.food_cost(state, TownLife.house_growth(state, true))


## The forecast line for the campaign panel.
static func line(state: CampaignState) -> Array:
	var gain := income(state, state.day + 1) + Doctrine.value(state, "income")
	gain += CampaignSmithy.income(state, state.day + 1)
	return ["Dawn: +%d income · −%d upkeep · −%d food", [gain, upkeep(state), food(state)]]
