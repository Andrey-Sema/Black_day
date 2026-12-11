class_name KeepBuildingText
extends RefCounted
## Building-specific rows for the keep's construction cards.


static func rows(state: CampaignState, building: String) -> Array:
	var level := state.building_count(building)
	var limit := state.building_limit(building)
	var shown: Array = [[UiText.t("Built"), "%d/%d" % [level, limit]]]
	match building:
		"market":
			if state.town_rules != null:
				shown.append(
					[UiText.t("Food each morning"), UiText.t("%d g") % TownLife.food_cost(state)]
				)
		"house":
			if level < limit:
				var capacity := Settlement.housing_capacity(state.settlement_rules, level + 1)
				var tier := Settlement.refill_tier(level + 1)
				shown.append(
					[
						UiText.t("Next house"),
						UiText.t("%d townsfolk · tier %d squads") % [capacity, tier]
					]
				)
		"warehouse":
			var next := mini(limit, level + 1)
			shown.append(
				[UiText.t("Powder capacity"), str(PowderForecast.capacity(state.economy, next))]
			)
		"infirmary":
			shown.append_array(UiHints.infirmary_rows(state))
		"smithy":
			shown.append([UiText.t("Metal in store"), str(state.metal)])
			shown.append([UiText.t("Workers"), str(state.smithy_crew)])
		"armory":
			shown.append([UiText.t("Metal in store"), str(state.metal)])
			shown.append([UiText.t("Weapon kits"), str(state.kits)])
		"tenement":
			var economy := state.economy
			shown.append(
				[UiText.t("Per enemy killed"), UiText.t("%d g") % economy.tenement_kill_gold]
			)
			shown.append([UiText.t("Per morning"), UiText.t("%d g") % economy.tenement_daily])
	return shown
