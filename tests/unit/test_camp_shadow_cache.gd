extends TestCase


func test_shadow_cache_matches_rebuilding_through_reorders_and_removals() -> void:
	var cache := LandscapeLayer.CampShadows.new()
	var plain := MeshBatch.new()
	var canvas := Node2D.new()
	tree.root.add_child(canvas)
	for frame in 30:
		for batch: MeshBatch in [plain, cache]:
			batch.clear()
			if frame < 28:
				batch.ellipse(Vector2(10, 2), 20.0, Color.RED, 0.3)
			if frame < 20:
				batch.ring(Vector2.ONE, 23.0, 0.5 if frame < 10 else 1.0, Color.BLUE, 0.5)
			if frame < 25:
				batch.ellipse(Vector2(frame / 3, 2), 30.0, Color.GREEN, 0.2)
			if frame in [4, 5, 6]:
				batch.triangle(Vector2.ONE, Vector2.ZERO, Vector2.RIGHT, Color.WHITE)
				batch.stroke(Vector2.ONE, Vector2.UP, 0.5, Color.BLACK)
			if frame == 29:
				batch.ring(Vector2.ZERO, 50.0, 1.0, Color.RED)
		cache.flush(canvas.get_canvas_item())
		assert_eq(cache.points, plain.points)
		assert_eq(cache.colors, plain.colors)
		assert_eq(cache.indices, plain.indices)
	canvas.free()
