class_name StrategicMapPreview
extends RefCounted
## UI projection of the facade's preview: the requested destination may have an earlier
## battle stop. This is descriptive only. StrategicCampaign.march decides the actual route.


static func route(campaign: StrategicCampaign, destination: String) -> Dictionary:
	var proposed := campaign.preview(destination)
	if proposed.is_empty():
		return {}
	var full: PackedStringArray = proposed["route"]
	var complete := describe(campaign, full)
	if complete.is_empty():
		return {}
	var stops: Array = complete["known_stops"]
	var stop := destination
	var cost := DataConvert.to_int(complete["full_minutes"])
	var mission := ""
	var path := full
	if not stops.is_empty():
		var first: Dictionary = stops[0]
		stop = str(first["node"])
		mission = str(first["mission"])
		cost = DataConvert.to_int(first["minutes"])
		path = full.slice(0, full.find(stop) + 1)
	var arrival := campaign.snapshot.turn.minute() + cost
	return {
		"route": path,
		"stop": stop,
		"mission": mission,
		"minutes": cost,
		"day": arrival / StrategicTurn.DAY_MINUTES + 1,
		"full_route": full,
		"full_minutes": complete["full_minutes"],
		"known_stops": stops,
	}


## Authored paths only: the estimate excludes subsequent battle time, unknown
## encounters, recovery, and decisions. Never enumerate hostile turn positions.
static func describe(campaign: StrategicCampaign, path: PackedStringArray) -> Dictionary:
	if (
		path.size() < 2
		or path[0] != str(campaign.snapshot.turn.position(campaign.chapter.army).get("node", ""))
	):
		return {}
	var minutes := 0
	var stops: Array[Dictionary] = []
	for index in range(1, path.size()):
		var edge := campaign.chapter.roads.road_minutes(path[index - 1], path[index])
		if edge <= 0:
			return {}
		minutes += edge
		var mission := campaign.mission_at(path[index])
		if not mission.is_empty():
			stops.append({"node": path[index], "mission": mission, "minutes": minutes})
	return {"full_route": path, "full_minutes": minutes, "known_stops": stops}


## Two named alternatives at the authored fork. Verify the whole sequence and
## verify that the actual first order would enter that route. A missing edge or
## non-authored graph gets no speculation and no alternative order.
static func approaches(campaign: StrategicCampaign) -> Dictionary:
	if campaign.chapter.id != "road_to_reinhard" or campaign.chapter.goal != "reinhard_lands":
		return {}
	var options := {
		"north":
		PackedStringArray(
			[
				"west_fork",
				"north_track",
				"river_post",
				"north_ridge",
				"quarry_post",
				"west_road",
				"reinhard_lands"
			]
		),
		"south":
		PackedStringArray(
			[
				"west_fork",
				"south_track",
				"river_mill",
				"south_bank",
				"quarry_post",
				"west_road",
				"reinhard_lands"
			]
		),
	}
	var found := {}
	for side: String in options:
		var path: PackedStringArray = options[side]
		var plan := describe(campaign, path)
		if plan.is_empty():
			return {}
		var first := route(campaign, path[1])
		if first.is_empty() or first["route"] != path.slice(0, 2):
			return {}
		plan["waypoint"] = path[1]
		found[side] = plan
	return found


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
