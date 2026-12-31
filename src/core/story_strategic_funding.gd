class_name StoryStrategicFunding
extends RefCounted
## Immutable, authored permits for the opt-in strategic prototype. They decide who funds
## which mission and whether a verified verdict can change effective territorial control.

const MAX_POLICIES := 128
const MAX_FOLLOW := 3
const MAX_MINUTES := StoryCatalog.MAX_DAYS * StrategicTurn.DAY_MINUTES
const MAX_AMOUNT := 100000000
const MAX_WIRE_BYTES := 96 * 1024

var _rows: Dictionary = {}


static func read(map: StrategicRoadMap, raw: Variant) -> StoryStrategicFunding:
	if map == null or not raw is Dictionary:
		return null
	var rows: Dictionary = raw
	if rows.size() > MAX_POLICIES:
		return null
	var plan := StoryStrategicFunding.new()
	for key: Variant in rows:
		if not valid_id(key):
			return null
		var row := _read_row(map, rows[key])
		if row.is_empty():
			return null
		plan._rows[key] = row
	return (
		plan
		if (
			plan._valid_chains()
			and JSON.stringify(plan.write()).to_utf8_buffer().size() <= MAX_WIRE_BYTES
		)
		else null
	)


func permit(request: StoryOperationRequest) -> Dictionary:
	if request == null:
		return {}
	var row: Dictionary = _rows.get(request.mission_id, {})
	if row.is_empty() or row["army"] != request.army_id or row["node"] != request.node_id:
		return {}
	return row.duplicate(true)


func following(request: StoryOperationRequest, end_minute: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var row := permit(request)
	var next: Array = row.get("following", [])
	for id: String in next:
		var item: Dictionary = _rows[id]
		end_minute += DataConvert.to_int(item["minutes"])
		result.append({"mission_id": id, "end_minute": end_minute})
	return result


func write() -> Dictionary:
	return _rows.duplicate(true)


func _valid_chains() -> bool:
	for row: Dictionary in _rows.values():
		var next: Array = row["following"]
		for id: String in next:
			var target: Dictionary = _rows.get(id, {})
			if (
				target.is_empty()
				or not (target["following"] as Array).is_empty()
				or row["army"] != target["army"]
				or row["node"] != target["node"]
			):
				return false
	return true


static func _read_row(map: StrategicRoadMap, raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	if row.size() != 8:
		return {}
	for key: String in ["army", "node", "site", "funder"]:
		if not valid_id(row.get(key)):
			return {}
	if not map.has_node(str(row["node"])):
		return {}
	var amounts := _read_amounts(row.get("amounts"))
	var minutes := integer(row.get("minutes"))
	var changes: Variant = row.get("control")
	var stages: Variant = row.get("following")
	if (
		amounts.is_empty()
		or minutes < 1
		or minutes > MAX_MINUTES
		or not changes is Dictionary
		or not stages is Array
	):
		return {}
	var control: Dictionary = changes
	var next: Array = stages
	if next.size() > MAX_FOLLOW:
		return {}
	for ending: Variant in control:
		if ending not in StoryOperationResult.ENDINGS or not valid_id(control[ending]):
			return {}
	var seen: Dictionary = {}
	for id: Variant in next:
		if not valid_id(id) or seen.has(id):
			return {}
		seen[id] = true
	return {
		"army": row["army"],
		"node": row["node"],
		"site": row["site"],
		"funder": row["funder"],
		"amounts": amounts,
		"minutes": minutes,
		"control": control.duplicate(true),
		"following": next.duplicate(true),
	}


static func _read_amounts(raw: Variant) -> Dictionary:
	if not raw is Dictionary or (raw as Dictionary).size() != 2:
		return {}
	var amounts: Dictionary = raw
	var gold := integer(amounts.get("gold"))
	var powder := integer(amounts.get("powder"))
	if gold < 0 or gold > MAX_AMOUNT or powder < 0 or powder > MAX_AMOUNT:
		return {}
	return {"gold": gold, "powder": powder}


static func valid_id(raw: Variant) -> bool:
	return raw is String and StoryCatalog.valid_id(str(raw))


static func integer(raw: Variant) -> int:
	return SquadCommand.read_int(raw) if raw is int or raw is float else -1
