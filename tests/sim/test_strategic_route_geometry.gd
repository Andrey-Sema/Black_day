extends TestCase
## Art-only path geometry. The actual chart contract is read for registration only;
## no campaign/turn/slot is opened, advanced or written.

const GEO = preload("res://src/view/strategic_route_geometry.gd")


static func _data(expanded: bool) -> Dictionary:
	var source := "res://data/strategy_expanded.json" if expanded else "res://data/strategy.json"
	return JSON.parse_string(FileAccess.get_file_as_string(source)) as Dictionary


static func _anchors(data: Dictionary) -> Dictionary[String, Vector2]:
	var result: Dictionary[String, Vector2] = {}
	for row: Dictionary in data["nodes"] as Array:
		var coords: Array = row["at"] as Array
		result[str(row["id"])] = Vector2(
			DataConvert.to_float(coords[0]), DataConvert.to_float(coords[1])
		)
	return result


func test_registered_paths_cover_both_artworks_and_preserve_anchors() -> void:
	for expanded: bool in [false, true]:
		var data := _data(expanded)
		var anchors := _anchors(data)
		var roads: Array = data["roads"] as Array
		assert_eq((GEO.EXPANDED if expanded else GEO.CLASSIC).size(), roads.size())
		for road: Dictionary in roads:
			var a := str(road["a"])
			var b := str(road["b"])
			var points := GEO.path(str(data["id"]), expanded, a, b, anchors[a], anchors[b])
			assert_true(points.size() > 2, "%s→%s must use the registered art" % [a, b])
			assert_eq(points[0], anchors[a], a)
			assert_eq(points[-1], anchors[b], b)
			for point: Vector2 in points:
				assert_true(Rect2(Vector2.ZERO, GEO.BOARD).has_point(point), str(point))
			for i in range(1, points.size()):
				assert_true(points[i - 1] != points[i], "zero length segment")
			var backwards := GEO.path(str(data["id"]), expanded, b, a, anchors[b], anchors[a])
			var expected := points.duplicate()
			expected.reverse()
			assert_eq(backwards, expected, "reverse must be exact")
			assert_eq(
				GEO.path(str(data["id"]), expanded, a, b, anchors[a], anchors[b]),
				points,
				"reverse lookup never mutates the authored data"
			)


func test_unregistered_map_or_changed_anchors_uses_straight_fallback() -> void:
	var a := Vector2(930, 275)
	var b := Vector2(700, 180)
	var straight := PackedVector2Array([a, b])
	assert_eq(GEO.path("other_map", false, "west_fork", "river_post", a, b), straight)
	assert_eq(GEO.path(GEO.CHART, true, "west_fork", "river_post", a, b), straight)
	assert_eq(GEO.path(GEO.CHART, false, "unknown", "river_post", a, b), straight)
	var moved := a + Vector2(1, 0)
	assert_eq(
		GEO.path(GEO.CHART, false, "west_fork", "river_post", moved, b),
		PackedVector2Array([moved, b])
	)


func test_fraction_is_arc_length_not_vertex_index_or_new_travel_time() -> void:
	var path := PackedVector2Array([Vector2.ZERO, Vector2(3, 0), Vector2(3, 4)])
	assert_near(GEO.length(path), 7.0)
	assert_eq(GEO.sample(path, 0.0), Vector2.ZERO)
	assert_eq(GEO.sample(path, 1.0), Vector2(3, 4))
	assert_eq(GEO.sample(path, -1.0), Vector2.ZERO)
	assert_eq(GEO.sample(path, 2.0), Vector2(3, 4))
	assert_eq(GEO.sample(path, NAN), Vector2.ZERO)
	assert_eq(GEO.sample(path, 0.5), Vector2(3, 0.5))
	assert_eq(GEO.sample(PackedVector2Array(), 0.5), Vector2.ZERO)
	assert_eq(GEO.sample(PackedVector2Array([Vector2.ONE]), 0.5), Vector2.ONE)


func test_all_real_edges_are_continuous_and_reversible_at_101_fractions() -> void:
	for expanded: bool in [false, true]:
		var data := _data(expanded)
		var anchors := _anchors(data)
		for road: Dictionary in data["roads"] as Array:
			var a := str(road["a"])
			var b := str(road["b"])
			var path := GEO.path(GEO.CHART, expanded, a, b, anchors[a], anchors[b])
			var reverse := GEO.path(GEO.CHART, expanded, b, a, anchors[b], anchors[a])
			var total := GEO.length(path)
			var previous := anchors[a]
			for step in range(101):
				var ratio := float(step) / 100.0
				var current := GEO.sample(path, ratio)
				assert_near(current.distance_to(GEO.sample(reverse, 1.0 - ratio)), 0.0, 0.001)
				assert_true(current.distance_to(previous) <= total / 100.0 + 0.002, "jump")
				previous = current
			assert_eq(previous, anchors[b])


func test_projection_uses_same_rect_and_fraction_at_compact_scales() -> void:
	var path := GEO.path(
		GEO.CHART, false, "west_fork", "river_post", Vector2(930, 275), Vector2(700, 180)
	)
	for scale: float in [0.49, 0.35]:
		var rect := Rect2(Vector2(12, 24), GEO.BOARD * scale)
		var projected := GEO.project(path, rect)
		assert_eq(projected[0], rect.position + rect.size * (path[0] / GEO.BOARD))
		assert_eq(projected[-1], rect.position + rect.size * (path[-1] / GEO.BOARD))
		for i in range(11):
			var ratio := float(i) / 10.0
			var expected := rect.position + rect.size * (GEO.sample(path, ratio) / GEO.BOARD)
			assert_near(GEO.sample(projected, ratio).distance_to(expected), 0.0, 0.001)
