class_name StrategicOperationWindow
extends RefCounted
## Authored strategic clock for one or more independently admitted tactical phases.
## Calendar time is explicit; battle ticks never advance it or launch another owner.

# Defensive validation limits, not campaign duration/phase balance.
const MAX_DURATION := 31 * 1440
const MAX_PHASES := 8

var chain_id: String
var operation_id: String
var first_minute: int
var start_minute: int
var end_minute: int
var phase: int
var _following: Array[Dictionary] = []


static func start(
	id: String, minute: int, until: int, following: Array
) -> StrategicOperationWindow:
	return read(
		{
			"chain_id": id,
			"operation_id": id,
			"first_minute": minute,
			"start_minute": minute,
			"end_minute": until,
			"phase": 1,
			"following": following,
		}
	)


func write() -> Dictionary:
	return {
		"chain_id": chain_id,
		"operation_id": operation_id,
		"first_minute": first_minute,
		"start_minute": start_minute,
		"end_minute": end_minute,
		"phase": phase,
		"following": _following.duplicate(true),
	}


func next_mission() -> String:
	return str(_following[0]["mission_id"]) if not _following.is_empty() else ""


func successor(id: String) -> StrategicOperationWindow:
	if _following.is_empty():
		return null
	var rest := _following.duplicate(true)
	var step: Dictionary = rest.pop_front()
	return read(
		{
			"chain_id": chain_id,
			"operation_id": id,
			"first_minute": first_minute,
			"start_minute": end_minute,
			"end_minute": step["end_minute"],
			"phase": phase + 1,
			"following": rest,
		}
	)


static func read(raw: Variant) -> StrategicOperationWindow:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if (
		row.size() != 7
		or not _id(row.get("chain_id"))
		or not _id(row.get("operation_id"))
		or not row.get("following") is Array
	):
		return null
	var window := StrategicOperationWindow.new()
	window.chain_id = str(row["chain_id"])
	window.operation_id = str(row["operation_id"])
	window.first_minute = _integer(row.get("first_minute"))
	window.start_minute = _integer(row.get("start_minute"))
	window.end_minute = _integer(row.get("end_minute"))
	window.phase = _integer(row.get("phase"))
	var following: Array = row["following"]
	return window if window._valid_head() and window._read_following(following) else null


func _valid_head() -> bool:
	if (
		first_minute < 0
		or first_minute > start_minute
		or start_minute >= end_minute
		or end_minute > StrategicTurn.MAX_MINUTE
		or end_minute - first_minute > MAX_DURATION
		or phase < 1
		or phase > MAX_PHASES
	):
		return false
	if phase == 1:
		return chain_id == operation_id and first_minute == start_minute
	return chain_id != operation_id and _day(start_minute) - _day(first_minute) >= phase - 1


func _read_following(following: Array) -> bool:
	if following.size() > MAX_PHASES - phase:
		return false
	var previous_start := start_minute
	var previous_end := end_minute
	for item: Variant in following:
		if not item is Dictionary:
			return false
		var row: Dictionary = item
		var until := _integer(row.get("end_minute"))
		if (
			row.size() != 2
			or not _id(row.get("mission_id"))
			or _day(previous_end) <= _day(previous_start)
			or until <= previous_end
			or until > StrategicTurn.MAX_MINUTE
			or until - first_minute > MAX_DURATION
		):
			return false
		_following.append({"mission_id": str(row["mission_id"]), "end_minute": until})
		previous_start = previous_end
		previous_end = until
	return true


func follows(last: Dictionary, pending: Dictionary, disposition: String) -> bool:
	return (
		phase == 1
		or (
			disposition == "result"
			and last.get("army_id") == pending.get("army_id")
			and last.get("node_id") == pending.get("node_id")
			and _integer(last.get("day")) < _integer(pending.get("day"))
		)
	)


static func _day(value: int) -> int:
	return value / StrategicTurn.DAY_MINUTES + 1


static func _id(value: Variant) -> bool:
	return value is String and StoryCatalog.valid_id(str(value))


static func _integer(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1
