class_name StrategicMapPreview
extends RefCounted
## UI projection of the facade's preview: the requested destination may have an earlier
## battle stop. This is descriptive only. StrategicCampaign.march decides the actual route.


static func route(campaign: StrategicCampaign, destination: String) -> Dictionary:
	var quote := campaign.march_quote(destination)
	if quote.is_empty():
		return {}
	var full: PackedStringArray = quote["full_route"]
	var path: PackedStringArray = quote["route"]
	var complete := describe(campaign, full)
	if complete.is_empty():
		return {}
	var stops: Array = complete["known_stops"]
	var stop := str(quote["stop"])
	var mission := str(quote["mission"])
	var cost := DataConvert.to_int(complete["full_minutes"])
	if not mission.is_empty() and not stops.is_empty():
		cost = DataConvert.to_int((stops[0] as Dictionary)["minutes"])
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
		"admitted": quote["ok"],
		"problem": quote["problem"],
		"readiness": quote["readiness"],
	}


## Readiness may be refreshed after flushing whole clock minutes; do not silently
## issue a different first route or battle than the player confirmed.
static func same_order(shown: Dictionary, current: Dictionary) -> bool:
	return (
		shown.get("route") == current.get("route")
		and shown.get("mission") == current.get("mission")
	)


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
		# This is a descriptive first-edge check, not the selected order's
		# readiness/admission. That is calculated when the waypoint is chosen.
		# A positive-cost shortest route ending at path[1] cannot pass that
		# node and then return, so the exact two-node match also fixes its
		# possible first battle prefix without a second full roster quote.
		var first := campaign.preview(path[1])
		if first.is_empty() or first["route"] != path.slice(0, 2):
			return {}
		plan["waypoint"] = path[1]
		found[side] = plan
	return found


static func moving(campaign: StrategicCampaign) -> bool:
	return campaign.snapshot.turn.is_marching(campaign.chapter.army)


static func nearest_income(campaign: StrategicCampaign) -> int:
	var estate := campaign.snapshot.estate
	var account := estate.catalog.account_for(campaign.chapter.player)
	var gold := 0
	for grant: Dictionary in estate.holdings.dawn_grants():
		if grant["account"] == account:
			var amounts: Dictionary = grant["amounts"]
			gold += DataConvert.to_int(amounts.get("gold", 0))
	return gold
