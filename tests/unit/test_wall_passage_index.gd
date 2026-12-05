extends TestCase


func test_same_tick_gate_and_breach_changes_are_visible_to_every_query() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var gate := wall.segments[wall.gate_index]
	var center := wall.center(gate)
	var start := center + Vector2(150, 0)
	var goal := center - Vector2(180, 0)
	assert_true(wall.nearest_passage(start, goal, 12.0) == null)
	gate.leaves_open = true
	assert_eq(wall.nearest_passage(start, goal, 12.0), gate)
	gate.grate_raised = false
	assert_true(wall.nearest_passage(start, goal, 12.0) == null)
	gate.damage(gate.hp)
	assert_eq(wall.nearest_passage(start, goal, 12.0), gate)
	assert_eq(wall.nearest_passage(start, goal, 25.0), gate, "a breach is wider than a gate")
	gate.repair(1)
	assert_true(wall.nearest_passage(start, goal, 12.0) == null)
	gate.grate_raised = true
	assert_eq(wall.nearest_passage(start, goal, 12.0), gate)
	assert_true(wall.nearest_passage(start, goal, 25.0) == null, "the opening is strictly wider")
	gate.reset_gate()
	assert_true(wall.nearest_passage(start, goal, 12.0) == null)


func test_sorted_cache_keeps_ties_and_never_includes_a_rear_gate() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var a := wall.segments[3]
	var b := wall.segments[5]
	var y := (a.center() + b.center()) * 0.5
	var start := Vector2(wall.x + 70, y)
	var goal := Vector2(wall.x - 100, y)
	for piece in wall.ring.pieces:
		if piece.gate:
			piece.leaves_open = true
	assert_true(wall.nearest_passage(start, goal, 10.0) == null)
	# Reverse insertion order and a second update that does not add a duplicate.
	b.hp = 0
	a.hp = 0
	a.hp = 0
	assert_eq(wall.nearest_passage(start, goal, 10.0), a)
	a.hp = a.max_hp
	assert_eq(wall.nearest_passage(start, goal, 10.0), b)


func test_index_matches_linear_scan_through_mixed_runtime_writes_and_restore() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 9, db.siege.march_field())
	SiegeSetup.install(world, false)
	var wall := world.siege.fortress
	var rng := RandomNumberGenerator.new()
	rng.seed = 579
	for i in 300:
		var piece := wall.segments[rng.randi_range(0, wall.segments.size() - 1)]
		match rng.randi_range(0, 5):
			0:
				piece.hp = 0
			1:
				piece.repair(20)
			2:
				piece.leaves_open = not piece.leaves_open
			3:
				piece.grate_raised = not piece.grate_raised
			4:
				piece.gate = not piece.gate
			5:
				piece.reset_gate()
		var a := Vector2(wall.x + 200.0, rng.randf_range(0.0, wall.bounds.size.y))
		var b := Vector2(wall.x - 230.0, rng.randf_range(0.0, wall.bounds.size.y))
		var radius := rng.randf_range(5.0, 32.0)
		assert_eq(wall.nearest_passage(a, b, radius), _reference(wall, a, b, radius))
	# Restoration writes HP and leaves in a different order from the live game.
	var gate := wall.segments[wall.gate_index]
	gate.gate = true
	gate.hp = 0
	var state := CampaignFort.snapshot(world.siege)
	var restored := SimWorld.new(db, 9, db.siege.march_field())
	SiegeSetup.install(restored, false)
	CampaignFort.restore(restored.siege, state)
	var copy := restored.siege.fortress
	var gate_center := copy.center(copy.segments[copy.gate_index])
	var origin := gate_center + Vector2.RIGHT * 80.0
	var target := gate_center + Vector2.LEFT * 80.0
	assert_eq(copy.nearest_passage(origin, target, 24.0), copy.segments[copy.gate_index])


static func _reference(
	wall: SiegeFortress, origin: Vector2, target: Vector2, radius: float
) -> SiegeSegment:
	var selected: SiegeSegment
	var best := INF
	for candidate in wall.segments:
		var opening := wall.passage_band(candidate)
		if not candidate.passable() or opening.y - opening.x <= 2.0 * radius:
			continue
		var center := wall.center(candidate)
		var cost := origin.distance_to(center) + center.distance_to(target)
		if cost < best:
			best = cost
			selected = candidate
	return selected
