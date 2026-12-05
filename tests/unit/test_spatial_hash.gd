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


func test_opponent_cache_keeps_live_bodies_order_and_invalidation() -> void:
	var grid := SpatialHash.new(64.0, Rect2(-128, -128, 256, 256))
	grid.opponent_cache_enabled = true
	grid.opponent_cache_profile = true
	var ally := _unit(6, Vector2.ZERO)
	var before := SimUnit.new(8, def, 1, Vector2(-65, -65))
	var first := SimUnit.new(5, def, 1, Vector2(12, 11))
	var second := SimUnit.new(3, def, 1, Vector2(14, 15))
	for body: SimUnit in [ally, first, second, before]:
		grid.insert(body)
	var center := Vector2(1, 1)
	var scratch: Array[SimUnit] = []
	var reference: Array[SimUnit] = []
	grid.query_opponents(center, 67.0, 0, reference)
	var warm := grid.opponent_candidates(center, 67.0, 0, scratch)
	assert_eq(_ids(warm), _ids(reference))
	assert_eq(_ids(warm), PackedInt32Array([8, 5, 3]), "row order then insertion, not ID")
	assert_true(warm.is_read_only())
	first.state = SimUnit.State.DEAD  # UnitAI must still see the live state change.
	second.pos = Vector2(21, 19)
	grid.move(second)
	ally.pos = Vector2(75, 13)  # Membership changed, but not in the queried enemy layer.
	grid.move(ally)
	var reused := grid.opponent_candidates(Vector2(2, 2), 68.0, 0, scratch)
	assert_true(is_same(warm, reused), "same bounds and enemy membership")
	assert_eq(reused[2].pos, Vector2(21, 19))
	assert_false(reused[1].is_alive())
	assert_eq(grid.opponent_cache_hits, 1)
	grid.remove(first)
	grid.remove(before)
	second.pos = Vector2(210, -66)
	grid.move(second)
	var reinforcement := SimUnit.new(11, def, 1, Vector2(-9, -9))
	grid.insert(reinforcement)
	var rebuilt := grid.opponent_candidates(center, 67.0, 0, scratch)
	assert_false(is_same(warm, rebuilt))
	assert_eq(_ids(rebuilt), PackedInt32Array([11]))
	assert_eq(grid.opponent_cache_resets, 2)


func test_opponent_cache_matches_sparse_edges_and_general_team_fallback() -> void:
	var dense := SpatialHash.new(64.0, Rect2(-64, -64, 128, 128))
	var sparse := SpatialHash.new(64.0)
	dense.opponent_cache_enabled = true
	sparse.opponent_cache_enabled = true
	# Rows with both dense and sparse buckets, including a cell left of the dense edge.
	for i in 12:
		var pos := Vector2(-193 + i * 32, -65 + (i % 3) * 64)
		dense.insert(SimUnit.new(i, def, i % 2, pos))
		sparse.insert(SimUnit.new(i, def, i % 2, pos))
	var scratch: Array[SimUnit] = []
	var expected: Array[SimUnit] = []
	for i in 3:
		for team in 2:
			scratch.clear()
			expected.clear()
			sparse.query_opponents(Vector2(-80, -5), 127.0, team, expected)
			assert_eq(
				_ids(dense.opponent_candidates(Vector2(-80, -5), 127.0, team, scratch)),
				_ids(expected)
			)
			scratch.clear()
			assert_eq(
				_ids(sparse.opponent_candidates(Vector2(-80, -5), 127.0, team, scratch)),
				_ids(expected)
			)
	var neutral := SimUnit.new(99, def, 9, Vector2(-65, -65))
	dense.insert(neutral)
	scratch.clear()
	var fallback := dense.opponent_candidates(Vector2.ZERO, 127.0, 0, scratch)
	assert_true(is_same(fallback, scratch) and fallback.has(neutral))
	dense.remove(neutral)  # Return from the general path to a still-valid two-team cache.
	scratch.clear()
	expected.clear()
	dense.query_opponents(Vector2(-80, -5), 127.0, 0, expected)
	var restored := dense.opponent_candidates(Vector2(-80, -5), 127.0, 0, scratch)
	assert_eq(_ids(restored), _ids(expected))


func test_opponent_cache_has_a_bounded_key_count_and_clears_on_disable() -> void:
	var grid := SpatialHash.new(64.0)
	grid.opponent_cache_enabled = true
	grid.opponent_cache_profile = true
	var scratch: Array[SimUnit] = []
	for x in SpatialHash.OPPONENT_CACHE_MAX_RECTS:
		grid.opponent_candidates(Vector2(x * 64, 0), 0.0, 0, scratch)
	var overflow := Vector2(SpatialHash.OPPONENT_CACHE_MAX_RECTS * 64, 0)
	assert_true(is_same(grid.opponent_candidates(overflow, 0.0, 0, scratch), scratch))
	var cached := grid.opponent_candidates(Vector2.ZERO, 0.0, 0, scratch)
	assert_eq(grid.opponent_cache_hits, 1, "an existing key still hits when full")
	grid.opponent_cache_enabled = false
	var enemy := SimUnit.new(2, def, 1, Vector2.ZERO)
	grid.insert(enemy)
	grid.opponent_cache_enabled = true
	var fresh := grid.opponent_candidates(Vector2.ZERO, 0.0, 0, scratch)
	assert_false(is_same(cached, fresh))
	assert_eq(_ids(fresh), PackedInt32Array([2]))


func test_opponent_cache_rebuilds_both_layers_when_membership_changes_team() -> void:
	var grid := SpatialHash.new(64.0)
	grid.opponent_cache_enabled = true
	var scratch: Array[SimUnit] = []
	var body := _unit(1, Vector2.ZERO)
	grid.insert(body)
	assert_eq(_ids(grid.opponent_candidates(Vector2.ZERO, 40.0, 1, scratch)), PackedInt32Array([1]))
	assert_empty(grid.opponent_candidates(Vector2.ZERO, 40.0, 0, scratch))
	# Team is immutable while indexed; remove before replacing its membership.
	grid.remove(body)
	body.team = 1
	grid.insert(body)
	assert_empty(grid.opponent_candidates(Vector2.ZERO, 40.0, 1, scratch))
	assert_eq(_ids(grid.opponent_candidates(Vector2.ZERO, 40.0, 0, scratch)), PackedInt32Array([1]))
