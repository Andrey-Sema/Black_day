extends TestCase
## Road costs and access scopes here are fixtures; the real world map is not authored yet.

const START := "qa_start"
const A := "qa_a"
const B := "qa_b"
const DEST := "qa_destination"
const HIDDEN := "qa_hidden_shortcut"
const ISLAND := "qa_island"
const ARMY := "qa_army"


static func _definition() -> Dictionary:
	return {
		"nodes": [START, A, B, DEST, HIDDEN, ISLAND],
		"roads":
		[
			{"a": START, "b": A, "minutes": 1000},
			{"a": START, "b": B, "minutes": 1500},
			{"a": A, "b": B, "minutes": 5000},
			{"a": A, "b": DEST, "minutes": 2000},
			{"a": B, "b": DEST, "minutes": 1500},
			{"a": START, "b": HIDDEN, "minutes": 1},
			{"a": HIDDEN, "b": DEST, "minutes": 1},
		],
	}


func test_shortest_route_and_budget_are_only_a_read_only_preview() -> void:
	var map := StrategicRoadMap.read(_definition())
	var turn := StrategicTurn.start(map, {ARMY: START})
	var before := turn.write()
	var nodes := PackedStringArray([START, A, B, DEST])
	var roads := [[START, A], [START, B], [A, B], [A, DEST], [B, DEST]]
	var preview := StrategicRoutePreview.find(map, START, DEST, nodes, roads, 9000, 1080)
	assert_eq(
		preview,
		{
			"route": PackedStringArray([START, A, DEST]),
			"minutes": 3000,
			"arrival_minute": 12000,
			"arrival_day": 9,
			"arrival_week": 2,
			"within_budget": false,
			"minutes_over_budget": 1920,
		}
	)
	assert_eq(turn.write(), before, "preview never changes an army, the clock, or the order queue")
	var route: PackedStringArray = preview["route"]
	assert_true(turn.plan(ARMY, route), "the route is usable by the existing physical plan path")
	assert_eq(turn.position(ARMY), {"node": START})
	assert_eq(turn.advance(3000), 3000)
	assert_eq(turn.position(ARMY), {"node": DEST})
	assert_eq(turn.minute(), 3000)


func test_permission_scope_can_block_roads_even_between_two_visible_nodes() -> void:
	var map := StrategicRoadMap.read(_definition())
	var nodes := PackedStringArray([START, A, B, DEST, HIDDEN, ISLAND])
	var limited := [[START, B], [B, DEST]]
	var preview := StrategicRoutePreview.find(map, START, DEST, nodes, limited, 0, 3000)
	assert_eq(preview.get("route"), PackedStringArray([START, B, DEST]))
	assert_eq(preview.get("within_budget"), true)
	assert_eq(StrategicRoutePreview.find(map, START, ISLAND, nodes, limited, 0, 1000), {})
	assert_eq(StrategicRoutePreview.find(map, START, DEST, nodes, [], 0, 1000), {})
	var enabled := [[START, HIDDEN], [HIDDEN, DEST]]
	var shortcut := StrategicRoutePreview.find(map, START, DEST, nodes, enabled, 0, 2)
	assert_eq(shortcut.get("minutes"), 2)
	assert_eq(shortcut.get("route"), PackedStringArray([START, HIDDEN, DEST]))
	var missing_node := PackedStringArray([START, DEST])
	assert_eq(StrategicRoutePreview.find(map, START, DEST, missing_node, enabled, 0, 1000), {})


func test_lexical_tie_is_independent_of_map_and_permission_insertion_order() -> void:
	var definition := _definition()
	var raw_nodes: Array = definition["nodes"]
	var raw_roads: Array = definition["roads"]
	var nodes := PackedStringArray([B, A, DEST, START])
	var roads := [[B, DEST], [A, DEST], [B, A], [START, B], [START, A]]
	var first := StrategicRoadMap.read(definition)
	var answer := StrategicRoutePreview.find(first, START, DEST, nodes, roads, 0, 9000)
	raw_nodes.reverse()
	raw_roads.reverse()
	for row: Dictionary in raw_roads:
		var a: String = row["a"]
		row["a"] = row["b"]
		row["b"] = a
	nodes.reverse()
	roads.reverse()
	for pair: Array in roads:
		pair.reverse()
	var second := StrategicRoadMap.read(definition)
	assert_eq(StrategicRoutePreview.find(second, START, DEST, nodes, roads, 0, 9000), answer)
	assert_eq(answer.get("route"), PackedStringArray([START, A, DEST]))


func test_invalid_scope_and_calendar_values_are_not_inferred_or_corrected() -> void:
	var map := StrategicRoadMap.read(_definition())
	var nodes := PackedStringArray([START, DEST, A])
	var roads := [[START, A], [A, DEST]]
	for bad: Array in [
		[[START, DEST]],
		[[START, A], [A, START]],
		[[START, A], [A, HIDDEN]],
		[[START, A, DEST]],
		[[START, 1]],
		[null],
	]:
		assert_eq(StrategicRoutePreview.find(map, START, DEST, nodes, bad, 0, 10000), {}, str(bad))
	for bad: PackedStringArray in [
		PackedStringArray([START, A, DEST, A]),
		PackedStringArray([START, A, DEST, "qa_missing"]),
		PackedStringArray([START, A]),
	]:
		assert_eq(StrategicRoutePreview.find(map, START, DEST, bad, roads, 0, 10000), {})
	assert_eq(StrategicRoutePreview.find(map, START, DEST, nodes, roads, -1, 10000), {})
	assert_eq(StrategicRoutePreview.find(map, START, DEST, nodes, roads, 0, -1), {})
	assert_eq(
		StrategicRoutePreview.find(map, START, DEST, nodes, roads, StrategicTurn.MAX_MINUTE - 1, 1),
		{}
	)
	var here := StrategicRoutePreview.find(map, START, START, nodes, [], 0, 0)
	assert_eq(here.get("route"), PackedStringArray([START]))
	assert_eq(here.get("minutes"), 0)
	assert_eq(here.get("within_budget"), true)


func test_synthetic_615_nodes_can_preview_a_long_route_without_overflow() -> void:
	var nodes := PackedStringArray()
	var roads: Array = []
	var allowed: Array = []
	for i in 615:
		nodes.append("qa_%03d" % i)
	for i in nodes.size() - 1:
		roads.append({"a": nodes[i], "b": nodes[i + 1], "minutes": 2})
		allowed.append([nodes[i], nodes[i + 1]])
		if i + 10 < nodes.size():
			roads.append({"a": nodes[i], "b": nodes[i + 10], "minutes": 20})
			allowed.append([nodes[i], nodes[i + 10]])
	var map := StrategicRoadMap.read({"nodes": Array(nodes), "roads": roads})
	var result := StrategicRoutePreview.find(map, nodes[0], nodes[-1], nodes, allowed, 0, 1228)
	assert_eq(result.get("route"), nodes)
	assert_eq(result.get("minutes"), 1228)
	assert_eq(result.get("within_budget"), true)


func test_frontier_replaces_suboptimal_discovered_distances() -> void:
	var nodes := PackedStringArray([START, A, B, DEST])
	var roads := [
		{"a": DEST, "b": A, "minutes": 80},
		{"a": DEST, "b": B, "minutes": 1},
		{"a": B, "b": A, "minutes": 2},
		{"a": A, "b": START, "minutes": 100},
		{"a": B, "b": START, "minutes": 1000},
		{"a": START, "b": DEST, "minutes": 2000},
	]
	var allowed: Array = []
	for road: Dictionary in roads:
		allowed.append([road["a"], road["b"]])
	var map := StrategicRoadMap.read({"nodes": Array(nodes), "roads": roads})
	var preview := StrategicRoutePreview.find(map, START, DEST, nodes, allowed, 0, 103)
	assert_eq(preview.get("route"), PackedStringArray([START, A, B, DEST]))
	assert_eq(preview.get("minutes"), 103)
	assert_eq(preview.get("within_budget"), true)
