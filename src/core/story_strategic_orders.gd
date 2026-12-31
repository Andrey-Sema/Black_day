class_name StoryStrategicOrders
extends RefCounted
## Validate equal-minute v4 map edits by replaying the existing public order API.
## An appended order is not permission to edit army coordinates or NPC receipts.


static func allowed(
	estate: StoryStrategicEstate, army: String, path: PackedStringArray, mission: String, day: int
) -> bool:
	if path.size() < 2 or (estate.training_active() and army == estate.retinue_rules["army"]):
		return false
	if mission.is_empty():
		return true
	var sample := StoryOperationRequest.make("route_preview", army, mission, path[-1], day)
	return (
		(estate.can_deploy(army, day) or estate.can_replenish_at(army, path[-1], day))
		and not estate.permits.permit(sample).is_empty()
	)


static func continues(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	var old := before.turn.write()
	var new := after.turn.write()
	if old == new:
		return true
	var copy := StrategicTurn.read(before.turn.road_map(), old)
	if copy == null:
		return false
	var estate := before.estate
	var added := _order_added(old["orders"] as Array, new["orders"] as Array)
	var changed := (
		_replay_order(copy, estate, added)
		if not added.is_empty()
		else _replay_plan(copy, estate, old["armies"] as Dictionary, new)
	)
	return changed and copy.write() == new


static func _order_added(old: Array, new: Array) -> Dictionary:
	if new.size() != old.size() + 1:
		return {}
	var previous := {}
	for entry: Dictionary in old:
		previous[entry["id"]] = entry
	var candidate := {}
	for entry: Dictionary in new:
		var id: String = entry["id"]
		if previous.has(id):
			if previous[id] != entry:
				return {}
		elif not candidate.is_empty() or entry["status"] != "pending":
			return {}
		else:
			candidate = entry
	return candidate


static func _replay_order(
	cursor: StrategicTurn, estate: StoryStrategicEstate, row: Dictionary
) -> bool:
	var army: String = row["army_id"]
	var path := PackedStringArray(row["route"] as Array)
	var mission: String = row["mission_id"]
	return (
		allowed(estate, army, path, mission, cursor.day())
		and cursor.schedule_order(
			str(row["id"]), DataConvert.to_int(row["minute"]), army, path, mission
		)
	)


static func _replay_plan(
	cursor: StrategicTurn, estate: StoryStrategicEstate, old: Dictionary, new: Dictionary
) -> bool:
	var current: Dictionary = new["armies"]
	var intent: Dictionary = new["intent"]
	if old.size() != current.size():
		return false
	var army := ""
	var path := PackedStringArray()
	for id: String in current:
		var row: Dictionary = current[id]
		if not old.has(id):
			return false
		if row == old[id]:
			continue
		if not army.is_empty():
			return false
		army = id
		path.append(str(row["node"]))
		path.append_array(PackedStringArray(row["route"] as Array))
	var mission := str(intent["mission_id"]) if intent.get("army_id") == army else ""
	return (
		not army.is_empty()
		and allowed(estate, army, path, mission, cursor.day())
		and cursor.plan(army, path, mission)
	)
