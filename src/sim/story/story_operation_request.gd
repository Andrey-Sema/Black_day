class_name StoryOperationRequest
extends RefCounted
## The strategic controller assigns these identities. No tactical rules, army lock or
## mutable world lives in a request. Copy at the boundary with write()/read().

const VERSION := 1

var operation_id: String
var army_id: String
var mission_id: String
var node_id: String
var day: int


static func make(
	p_operation_id: String, p_army_id: String, p_mission_id: String, p_node_id: String, p_day: int
) -> StoryOperationRequest:
	for id: String in [p_operation_id, p_army_id, p_mission_id, p_node_id]:
		if not StoryCatalog.valid_id(id):
			return null
	if p_day < 1 or p_day > 2147483647:
		return null
	var request := StoryOperationRequest.new()
	request.operation_id = p_operation_id
	request.army_id = p_army_id
	request.mission_id = p_mission_id
	request.node_id = p_node_id
	request.day = p_day
	return request


func write() -> Dictionary:
	return {
		"version": VERSION,
		"operation_id": operation_id,
		"army_id": army_id,
		"mission_id": mission_id,
		"node_id": node_id,
		"day": day,
	}


func same_as(other: StoryOperationRequest) -> bool:
	return other != null and write() == other.write()


static func read(raw: Variant) -> StoryOperationRequest:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if row.size() != 6 or _integer(row.get("version")) != VERSION:
		return null
	for key: String in ["operation_id", "army_id", "mission_id", "node_id"]:
		if not row.get(key) is String:
			return null
	return make(
		str(row["operation_id"]),
		str(row["army_id"]),
		str(row["mission_id"]),
		str(row["node_id"]),
		_integer(row.get("day"))
	)


static func _integer(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1
