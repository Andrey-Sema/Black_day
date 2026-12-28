class_name StrategicOrderCodec
extends RefCounted
## Validate and canonicalize strategic NPC orders at the authored and save boundaries.
## Ordering and dispatch receipts are independent of the tactical operation lifecycle.


static func before(a: Dictionary, b: Dictionary) -> bool:
	var a_minute: int = a["minute"]
	var b_minute: int = b["minute"]
	return a_minute < b_minute if a_minute != b_minute else str(a["id"]) < str(b["id"])


static func read(
	raw: Variant, map: StrategicRoadMap, armies: Dictionary, max_minute: int
) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row := raw as Dictionary
	if (
		row.size() != 6
		or not _id(row.get("id"))
		or not _id(row.get("army_id"))
		or not row.get("route") is Array
		or not row.get("mission_id") is String
		or not row.get("status") is String
	):
		return {}
	var due_minute := SquadCommand.read_int(row.get("minute"))
	var army_id := str(row["army_id"])
	var mission_id := str(row["mission_id"])
	if (
		due_minute <= 0
		or due_minute > max_minute
		or not armies.has(army_id)
		or (not mission_id.is_empty() and not StoryCatalog.valid_id(mission_id))
		or row["status"] not in ["accepted", "rejected", "pending"]
	):
		return {}
	var path := _order_path(map, row["route"] as Array)
	if path.is_empty():
		return {}
	return {
		"id": row["id"],
		"minute": due_minute,
		"army_id": army_id,
		"route": Array(path),
		"mission_id": mission_id,
		"status": row["status"],
	}


static func _order_path(map: StrategicRoadMap, raw: Array) -> PackedStringArray:
	if raw.size() < 2 or raw.size() > StrategicRoadMap.MAX_NODES:
		return []
	var path := PackedStringArray()
	for node: Variant in raw:
		if not node is String:
			return []
		path.append(str(node))
	return path if StrategicMarch.at(path[0]).plan(map, path) else PackedStringArray()


static func receipt_valid(
	order: Dictionary, done: bool, minute: int, arrival_deferred: bool
) -> bool:
	var due_minute := SquadCommand.read_int(order["minute"])
	if done:
		return due_minute <= minute and order["status"] != "pending"
	return (
		order["status"] == "pending"
		and (due_minute > minute or (due_minute == minute and arrival_deferred))
	)


static func _id(raw: Variant) -> bool:
	return raw is String and StoryCatalog.valid_id(str(raw))
