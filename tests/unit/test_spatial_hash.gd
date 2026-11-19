extends TestCase

var def: UnitDef = UnitDef.new()


func _unit(id: int, pos: Vector2) -> SimUnit:
	return SimUnit.new(id, def, 0, pos)


func test_insert_query_move_remove() -> void:
	var grid := SpatialHash.new(100.0)
	var a := _unit(1, Vector2(10, 10))
	var b := _unit(2, Vector2(450, 10))
	grid.insert(a)
	grid.insert(b)
	var found: Array[SimUnit] = []
	grid.query_radius(Vector2(0, 0), 50.0, found)
	assert_true(found.has(a) and not found.has(b), "only near unit")
	b.pos = Vector2(20, 20)
	grid.move(b)
	found.clear()
	grid.query_radius(Vector2(0, 0), 50.0, found)
	assert_true(found.has(b), "moved unit found")
	grid.remove(a)
	assert_eq(grid.size(), 1, "size after remove")
	assert_false(grid.has(a), "removed")


func test_negative_coordinates() -> void:
	var grid := SpatialHash.new(64.0)
	var a := _unit(7, Vector2(-5, -5))
	grid.insert(a)
	var found: Array[SimUnit] = []
	grid.query_radius(Vector2(-1, -1), 10.0, found)
	assert_true(found.has(a), "negative cell")


func test_query_matches_brute_force() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var grid := SpatialHash.new(128.0)
	var all: Array[SimUnit] = []
	for id in 300:
		var unit := _unit(id, Vector2(rng.randf_range(0, 3000), rng.randf_range(0, 600)))
		all.append(unit)
		grid.insert(unit)
	for q in 50:
		var center := Vector2(rng.randf_range(0, 3000), rng.randf_range(0, 600))
		var radius := rng.randf_range(10, 400)
		var found: Array[SimUnit] = []
		grid.query_radius(center, radius, found)
		for unit in all:
			if unit.pos.distance_to(center) <= radius and not found.has(unit):
				fail("query %d missed unit %d" % [q, unit.id])
				return
