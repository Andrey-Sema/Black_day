extends TestCase


func test_insert_query_move_remove() -> void:
	var grid := SpatialHash.new(100.0)
	grid.insert(1, Vector2(10, 10))
	grid.insert(2, Vector2(450, 10))
	var found: Array[int] = []
	grid.query_radius(Vector2(0, 0), 50.0, found)
	assert_true(found.has(1) and not found.has(2), "only near id")
	grid.move(2, Vector2(20, 20))
	found.clear()
	grid.query_radius(Vector2(0, 0), 50.0, found)
	assert_true(found.has(2), "moved id found")
	grid.remove(1)
	assert_eq(grid.size(), 1, "size after remove")
	assert_false(grid.has(1), "removed")


func test_negative_coordinates() -> void:
	var grid := SpatialHash.new(64.0)
	grid.insert(7, Vector2(-5, -5))
	var found: Array[int] = []
	grid.query_radius(Vector2(-1, -1), 10.0, found)
	assert_true(found.has(7), "negative cell")


func test_query_matches_brute_force() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var grid := SpatialHash.new(128.0)
	var points: Dictionary[int, Vector2] = {}
	for id in 300:
		var p := Vector2(rng.randf_range(0, 3000), rng.randf_range(0, 600))
		points[id] = p
		grid.insert(id, p)
	for q in 50:
		var center := Vector2(rng.randf_range(0, 3000), rng.randf_range(0, 600))
		var radius := rng.randf_range(10, 400)
		var found: Array[int] = []
		grid.query_radius(center, radius, found)
		for id: int in points:
			if points[id].distance_to(center) <= radius and not found.has(id):
				fail("query %d missed id %d" % [q, id])
				return
