class_name StrategicMapPreview
extends RefCounted
## UI projection of the facade's preview: the requested destination may have an earlier
## battle stop. This is descriptive only. StrategicCampaign.march decides the actual route.


static func route(campaign: StrategicCampaign, destination: String) -> Dictionary:
	var proposed := campaign.preview(destination)
	if proposed.is_empty():
		return {}
	var path: PackedStringArray = proposed["route"]
	var stop := destination
	var cost := 0
	var mission := ""
	for i in range(1, path.size()):
		cost += campaign.chapter.roads.road_minutes(path[i - 1], path[i])
		mission = campaign.mission_at(path[i])
		if not mission.is_empty():
			stop = path[i]
			path = path.slice(0, i + 1)
			break
	var arrival := campaign.snapshot.turn.minute() + cost
	return {
		"route": path,
		"stop": stop,
		"mission": mission,
		"minutes": cost,
		"day": arrival / StrategicTurn.DAY_MINUTES + 1,
	}


static func moving(campaign: StrategicCampaign) -> bool:
	var armies: Dictionary = campaign.snapshot.turn.write()["armies"]
	var march: Dictionary = armies.get(campaign.chapter.army, {})
	return not (march.get("route", []) as Array).is_empty()


static func nearest_income(campaign: StrategicCampaign) -> int:
	var estate := campaign.snapshot.estate
	var account := estate.catalog.account_for(campaign.chapter.player)
	var gold := 0
	for grant: Dictionary in estate.holdings.dawn_grants():
		if grant["account"] == account:
			var amounts: Dictionary = grant["amounts"]
			gold += DataConvert.to_int(amounts.get("gold", 0))
	return gold
