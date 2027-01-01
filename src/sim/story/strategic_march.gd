class_name StrategicMarch
extends RefCounted
## One army's position and untraversed road suffix. A march never changes calendar time.

var _node: String
var _route := PackedStringArray()
var _elapsed: int


static func at(node: String) -> StrategicMarch:
	var army := StrategicMarch.new()
	army._node = node
	return army


func plan(map: StrategicRoadMap, path: PackedStringArray) -> bool:
	if moving() or path.size() < 2 or path[0] != _node or not _valid_path(map, path):
		return false
	_route = path.slice(1)
	return true


static func _valid_path(map: StrategicRoadMap, path: PackedStringArray) -> bool:
	if path.is_empty() or path.size() > StrategicRoadMap.MAX_NODES or not map.has_node(path[0]):
		return false
	var visited: Dictionary[String, bool] = {path[0]: true}
	for index in range(1, path.size()):
		var node := path[index]
		if visited.has(node) or map.road_minutes(path[index - 1], node) == 0:
			return false
		visited[node] = true
	return true


func moving() -> bool:
	return not _route.is_empty()


## Destination is the final queued waypoint, not the next edge or current node.
func final_node() -> String:
	return _route[-1] if moving() else ""


## O(1) serialized suffix length for the owner's checkpoint budget.
func remaining_nodes() -> int:
	return _route.size()


func minutes_left(map: StrategicRoadMap) -> int:
	var result := -_elapsed
	var node := _node
	for next: String in _route:
		result += map.road_minutes(node, next)
		node = next
	return result


## A queued route is still at its origin until the first minute actually elapses.
func position(map: StrategicRoadMap) -> Dictionary:
	if _elapsed == 0:
		return {"node": _node}
	var next := _route[0]
	return {
		"from": _node, "to": next, "elapsed": _elapsed, "duration": map.road_minutes(_node, next)
	}


## Splitting a time step across frames or at a week boundary does not change the result.
func advance(map: StrategicRoadMap, minutes: int) -> void:
	var arrived := 0
	for next: String in _route:
		var left := map.road_minutes(_node, next) - _elapsed
		if minutes < left:
			_elapsed += minutes
			break
		minutes -= left
		_node = next
		_elapsed = 0
		arrived += 1
	if arrived > 0:
		_route = _route.slice(arrived)


## A witness at the departure node sees this first edge, never the route suffix.
func departure() -> PackedStringArray:
	if not moving() or _elapsed != 0:
		return PackedStringArray()
	return PackedStringArray([_node, _route[0]])


## Reverse this edge at the exact committed position. The old suffix is cancelled.
func turn_back(map: StrategicRoadMap) -> bool:
	if not moving() or _elapsed <= 0:
		return false
	var destination := _route[0]
	var length := map.road_minutes(_node, destination)
	_route = PackedStringArray([_node])
	_node = destination
	_elapsed = length - _elapsed
	return true


## At a waypoint, stopping or replacing the suffix never changes its coordinate.
func stop_at_node() -> bool:
	if _elapsed != 0:
		return false
	_route = PackedStringArray()
	return true


func leave_node(map: StrategicRoadMap, destination: String) -> bool:
	if _elapsed != 0 or map.road_minutes(_node, destination) <= 0:
		return false
	_route = PackedStringArray([destination])
	return true


func write() -> Dictionary:
	return {"node": _node, "route": Array(_route), "elapsed": _elapsed}


static func read(map: StrategicRoadMap, raw: Variant) -> StrategicMarch:
	if map == null or not raw is Dictionary:
		return null
	var data := raw as Dictionary
	if data.size() != 3 or not data.get("node") is String or not data.get("route") is Array:
		return null
	var route: Array = data["route"]
	if route.size() >= StrategicRoadMap.MAX_NODES:
		return null
	var node: String = data["node"]
	var path := PackedStringArray([node])
	for next: Variant in route:
		if not next is String:
			return null
		path.append(str(next))
	if not _valid_path(map, path):
		return null
	var elapsed := SquadCommand.read_int(data.get("elapsed"))
	var limit := 1 if route.is_empty() else map.road_minutes(node, path[1])
	if elapsed < 0 or elapsed >= limit:
		return null
	var army := at(node)
	army._route = path.slice(1)
	army._elapsed = elapsed
	return army
