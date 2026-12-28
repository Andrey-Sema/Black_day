extends RefCounted
## Reads fixture orders into the existing strategic owner; no parallel simulation.


static func plan_week(turn: StrategicTurn, fixture: Dictionary) -> bool:
	var marches: Array = fixture.get("marches", [])
	var npc: Dictionary = fixture.get("npc_order", {})
	for move: Dictionary in marches:
		var route: Array = move.get("route", [])
		if not turn.plan(
			str(move.get("army", "")), PackedStringArray(route), str(move.get("mission", ""))
		):
			return false
	var route: Array = npc.get("route", [])
	return turn.schedule_order(
		str(npc.get("id", "")),
		DataConvert.to_int(npc.get("due_minute"), -1),
		str(npc.get("army", "")),
		PackedStringArray(route)
	)


## This fixture explicitly exposes all its named roads; no live visibility policy is inferred.
static func preview_week(turn: StrategicTurn, fixture: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var graph: Dictionary = fixture["road_map"]
	var nodes := PackedStringArray(graph["nodes"] as Array)
	var links: Array = []
	for road: Dictionary in graph["roads"]:
		links.append([road["a"], road["b"]])
	var remaining := StrategicTurn.WEEK_MINUTES - turn.minute() % StrategicTurn.WEEK_MINUTES
	for march: Dictionary in fixture["marches"]:
		var army := str(march["army"])
		var current := turn.position(army)
		var route: Array = march["route"]
		var preview := StrategicRoutePreview.find(
			turn.road_map(),
			str(current.get("node", "")),
			str(route.back()),
			nodes,
			links,
			turn.minute(),
			remaining
		)
		result.append({"army": army, "preview": preview})
	return result
