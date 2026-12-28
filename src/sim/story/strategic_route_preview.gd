class_name StrategicRoutePreview
extends RefCounted
## Read-only planning over an explicitly authorized subgraph. The caller, not this planner,
## determines which roads/nodes are known and allowed. No result is an issued march order.
## Equal shortest paths choose the lexicographically first complete sequence of node IDs.

# Each positive road cost is bounded; a shortest path cannot revisit a node.
const UNKNOWN := StrategicRoadMap.MAX_NODES * StrategicRoadMap.MAX_ROAD_MINUTES + 1


static func find(
	map: StrategicRoadMap,
	origin: String,
	destination: String,
	allowed_nodes: PackedStringArray,
	allowed_roads: Array,
	start_minute: int,
	budget_minutes: int
) -> Dictionary:
	if (
		map == null
		or allowed_nodes.size() > StrategicRoadMap.MAX_NODES
		or allowed_roads.size() > StrategicRoadMap.MAX_ROADS
		or start_minute < 0
		or start_minute > StrategicTurn.MAX_MINUTE
		or budget_minutes < 0
		or budget_minutes > StrategicTurn.MAX_MINUTE - start_minute
	):
		return {}
	var names := allowed_nodes.duplicate()
	names.sort()
	var indices := _indices(map, names)
	if not indices.has(origin) or not indices.has(destination):
		return {}
	var links := _links(map, indices, allowed_roads)
	if links.is_empty():
		return {}
	var first := indices[origin]
	var last := indices[destination]
	var costs := _distances(links, last, first)
	var minutes := costs[first]
	if minutes == UNKNOWN or minutes > StrategicTurn.MAX_MINUTE - start_minute:
		return {}
	var path := _route(names, links, costs, first, last)
	if path.is_empty():
		return {}
	var arrival := start_minute + minutes
	return {
		"route": path,
		"minutes": minutes,
		"arrival_minute": arrival,
		"arrival_day": arrival / StrategicTurn.DAY_MINUTES + 1,
		"arrival_week": arrival / StrategicTurn.WEEK_MINUTES + 1,
		"within_budget": minutes <= budget_minutes,
		"minutes_over_budget": maxi(0, minutes - budget_minutes),
	}


static func _indices(map: StrategicRoadMap, nodes: PackedStringArray) -> Dictionary[String, int]:
	var result: Dictionary[String, int] = {}
	if nodes.size() > StrategicRoadMap.MAX_NODES:
		return result
	for index in nodes.size():
		var id := nodes[index]
		if result.has(id) or not map.has_node(id):
			return {}
		result[id] = index
	return result


## Build only the allowed adjacency; the search never enumerates an unknown neighbor.
static func _links(
	map: StrategicRoadMap, indices: Dictionary[String, int], roads: Array
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if roads.size() > StrategicRoadMap.MAX_ROADS:
		return result
	for index in indices.size():
		result.append({})
	for raw: Variant in roads:
		if not raw is Array or (raw as Array).size() != 2:
			return []
		var pair := raw as Array
		if not pair[0] is String or not pair[1] is String:
			return []
		var a: String = pair[0]
		var b: String = pair[1]
		if not indices.has(a) or not indices.has(b):
			return []
		var cost := map.road_minutes(a, b)
		var ai := indices[a]
		var bi := indices[b]
		if cost <= 0 or result[ai].has(bi):
			return []
		result[ai][bi] = cost
		result[bi][ai] = cost
	return result


## Dijkstra from the destination. Positive edges guarantee that each route successor has
## already settled when the origin does. The heap retains its distance and stable node index.
static func _distances(links: Array[Dictionary], last: int, first: int) -> PackedInt32Array:
	var costs := PackedInt32Array()
	costs.resize(links.size())
	costs.fill(UNKNOWN)
	costs[last] = 0
	var heap: Array[Vector2i] = [Vector2i(0, last)]
	while not heap.is_empty():
		var entry := _pop(heap)
		if entry.x != costs[entry.y]:
			continue  # a shorter path superseded this record
		if entry.y == first:
			break
		for next: int in links[entry.y]:
			var cost: int = links[entry.y][next]
			var found := entry.x + cost
			if found < costs[next]:
				costs[next] = found
				_push(heap, Vector2i(found, next))
	return costs


## Choose the first lexical neighbor on a shortest path. Decreasing distance rules out loops.
static func _route(
	names: PackedStringArray,
	links: Array[Dictionary],
	costs: PackedInt32Array,
	first: int,
	last: int
) -> PackedStringArray:
	var path := PackedStringArray([names[first]])
	var current := first
	while current != last:
		var successor := names.size()
		for next: int in links[current]:
			var cost: int = links[current][next]
			if costs[current] == cost + costs[next]:
				successor = mini(successor, next)
		if successor >= names.size():
			return []
		current = successor
		path.append(names[current])
	return path


static func _before(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x or (a.x == b.x and a.y < b.y)


static func _push(heap: Array[Vector2i], entry: Vector2i) -> void:
	var index := heap.size()
	heap.append(entry)
	while index > 0:
		var parent := (index - 1) / 2
		if not _before(entry, heap[parent]):
			break
		heap[index] = heap[parent]
		index = parent
	heap[index] = entry


static func _pop(heap: Array[Vector2i]) -> Vector2i:
	var first := heap[0]
	var tail := heap[-1]
	heap.pop_back()
	if heap.is_empty():
		return first
	var index := 0
	var left := 1
	while left < heap.size():
		var right := left + 1
		var child := right if right < heap.size() and _before(heap[right], heap[left]) else left
		if not _before(heap[child], tail):
			break
		heap[index] = heap[child]
		index = child
		left = 2 * index + 1
	heap[index] = tail
	return first
