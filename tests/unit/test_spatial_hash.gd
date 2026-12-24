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


## Cells over the field live in flat arrays, the rest in dictionaries. Either way a query must
## list the same bodies in the same order as a grid of dictionaries only: separation sums its
## pushes in that order and stops after MAX_PUSHES_PER_UNIT, so a reordering changes battles.
func test_dense_cells_answer_like_dictionary_cells_in_the_same_order() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var field := Rect2(0, 0, 1600, 640)
	var dense := SpatialHash.new(64.0, field)
	var sparse := SpatialHash.new(64.0)
	var all: Array[SimUnit] = []
	for id in 400:
		# A tenth of the bodies stand off the field, so both lookups are exercised.
		var outside := id % 10 == 0
		var pos := Vector2(rng.randf_range(0, 1600), rng.randf_range(0, 640))
		if outside:
			pos = Vector2(rng.randf_range(-300, 1900), rng.randf_range(-200, -1))
		var unit := SimUnit.new(id, def, id % 2, pos)
		all.append(unit)
		dense.insert(unit)
	var twins: Array[SimUnit] = []
	for unit in all:
		var twin := SimUnit.new(unit.id, def, unit.team, unit.pos)
		twins.append(twin)
		sparse.insert(twin)
	for round in 6:
		for q in 60:
			var center := Vector2(rng.randf_range(-200, 1800), rng.randf_range(-150, 700))
			var radius := rng.randf_range(5, 300)
			var team := q % 3 - 1  # -1: any team
			var a: Array[SimUnit] = []
			var b: Array[SimUnit] = []
			if team < 0:
				dense.query_radius(center, radius, a)
				sparse.query_radius(center, radius, b)
			else:
				dense.query_opponents(center, radius, team, a)
				sparse.query_opponents(center, radius, team, b)
			if _ids(a) != _ids(b):
				fail("round %d query %d: %s vs %s" % [round, q, _ids(a), _ids(b)])
				return
		# Move everybody, some across the field edge both ways, and remove a few.
		for i in all.size():
			var step := Vector2(rng.randf_range(-150, 150), rng.randf_range(-150, 150))
			all[i].pos += step
			twins[i].pos += step
			dense.move(all[i])
			sparse.move(twins[i])
		var gone := rng.randi_range(0, all.size() - 1)
		dense.remove(all[gone])
		sparse.remove(twins[gone])
		all.remove_at(gone)
		twins.remove_at(gone)
	assert_eq(dense.size(), sparse.size())


static func _ids(units: Array[SimUnit]) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for unit in units:
		ids.append(unit.id)
	return ids


## Empty cells share one bucket until their first body.
func test_a_body_shows_only_in_its_own_cell_and_grid() -> void:
	var area := Rect2(0, 0, 640, 640)
	var grid := SpatialHash.new(64.0, area)
	var other := SpatialHash.new(64.0, area)
	var a := _unit(1, Vector2(10, 10))
	grid.insert(a)
	var found: Array[SimUnit] = []
	grid.query_radius(Vector2(500, 500), 20.0, found)
	other.query_radius(Vector2(10, 10), 20.0, found)
	assert_true(found.is_empty(), "no other cell and no other grid has it")
	a.pos = Vector2(500, 500)
	grid.move(a)
	grid.query_radius(Vector2(500, 500), 20.0, found)
	assert_eq(found.size(), 1)
	found.clear()
	grid.query_opponents(Vector2(500, 500), 20.0, 1, found)
	assert_eq(found.size(), 1, "and its team's layer follows")
