class_name StrategicRoadMap
extends RefCounted
## An authored graph for the isolated strategic travel slice, not the current mission map.
## All road times are integer calendar minutes. Roads are traversable in both directions.

# Input bounds for the validator and checkpoint, not unlock or gameplay limits.
const MAX_NODES := 1024
const MAX_ROADS := 4096
const MAX_ROAD_MINUTES := 525600

var _roads: Dictionary[String, Dictionary] = {}
var _identity: String


static func read(raw: Variant) -> StrategicRoadMap:
	if not raw is Dictionary:
		return null
	var data := raw as Dictionary
	if data.size() != 2 or not data.get("nodes") is Array or not data.get("roads") is Array:
		return null
	var map := StrategicRoadMap.new()
	if not map._read_nodes(data["nodes"] as Array) or not map._read_roads(data["roads"] as Array):
		return null
	map._identity = JSON.stringify(map._roads).sha256_text()
	return map


func _read_nodes(rows: Array) -> bool:
	if rows.is_empty() or rows.size() > MAX_NODES:
		return false
	for raw: Variant in rows:
		if not raw is String:
			return false
		var id: String = raw
		if not StoryCatalog.valid_id(id) or _roads.has(id):
			return false
		_roads[id] = {}
	return true


func _read_roads(rows: Array) -> bool:
	if rows.size() > MAX_ROADS:
		return false
	for raw: Variant in rows:
		if not raw is Dictionary or not _read_road(raw as Dictionary):
			return false
	return true


func _read_road(row: Dictionary) -> bool:
	if row.size() != 3 or not row.get("a") is String or not row.get("b") is String:
		return false
	var a: String = row["a"]
	var b: String = row["b"]
	var minutes := SquadCommand.read_int(row.get("minutes"))
	if a == b or not _roads.has(a) or not _roads.has(b) or road_minutes(a, b) != 0:
		return false
	if minutes <= 0 or minutes > MAX_ROAD_MINUTES:
		return false
	_roads[a][b] = minutes
	_roads[b][a] = minutes
	return true


func has_node(id: String) -> bool:
	return _roads.has(id)


func road_minutes(a: String, b: String) -> int:
	var roads: Dictionary = _roads.get(a, {})
	return DataConvert.to_int(roads.get(b))


## A checkpoint binds the realized graph, independent of input order or road orientation.
func identity() -> String:
	return _identity
