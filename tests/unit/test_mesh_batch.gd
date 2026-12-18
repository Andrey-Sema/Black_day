extends TestCase
## MeshBatch builds its ellipses and rings from tables made once: the same vertices, colours
## and triangles, bit for bit, as working out every segment's angle (the reference below).


func test_tables_give_the_same_shapes_as_each_segment_worked_out() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var batch := MeshBatch.new()
	var reference := MeshBatch.new()
	for i in 40:
		var center := Vector2(rng.randf_range(-900, 900), rng.randf_range(-500, 500))
		var radius := rng.randf_range(0.5, 140.0)
		var color := Color(rng.randf(), rng.randf(), rng.randf(), rng.randf())
		var squash: float = [1.0, 0.34, 0.26, rng.randf_range(0.1, 1.0)][i % 4]
		batch.ellipse(center, radius, color, squash)
		_ellipse(reference, center, radius, color, squash)
		var width := rng.randf_range(1.0, 9.0)
		batch.ring(center, radius, width, color, squash)
		_ring(reference, center, radius, width, color, squash)
		batch.stroke(center, center + Vector2(radius, 3.0), width, color)
		reference.stroke(center, center + Vector2(radius, 3.0), width, color)
	assert_eq(batch.points, reference.points, "the same vertices")
	assert_eq(batch.colors, reference.colors, "the same colours")
	assert_eq(batch.indices, reference.indices, "the same triangles")


## MeshBatch.ellipse before its tables.
static func _ellipse(
	batch: MeshBatch, center: Vector2, radius: float, color: Color, squash: float
) -> void:
	var first := batch.points.size()
	batch._vertex(center, color)
	var faded := Color(color, 0.0)
	for i in MeshBatch.SEGMENTS:
		var edge := MeshBatch._edge(center, radius, squash, i)
		batch._vertex(edge, color)
		batch._vertex(edge + MeshBatch._normal(squash, i) * MeshBatch.FEATHER, faded)
	for i in MeshBatch.SEGMENTS:
		var a := first + 1 + i * 2
		var b := first + 1 + (i + 1) % MeshBatch.SEGMENTS * 2
		batch.indices.append_array(PackedInt32Array([first, a, b, a, a + 1, b + 1, a, b + 1, b]))


## MeshBatch.ring before its tables.
static func _ring(
	batch: MeshBatch, center: Vector2, radius: float, width: float, color: Color, squash: float
) -> void:
	var first := batch.points.size()
	var faded := Color(color, 0.0)
	for i in MeshBatch.SEGMENTS:
		var inner := MeshBatch._edge(center, radius - width * 0.5, squash, i)
		var outer := MeshBatch._edge(center, radius + width * 0.5, squash, i)
		var normal := MeshBatch._normal(squash, i) * MeshBatch.FEATHER
		batch._vertex(inner - normal, faded)
		batch._vertex(inner, color)
		batch._vertex(outer, color)
		batch._vertex(outer + normal, faded)
	for i in MeshBatch.SEGMENTS:
		var a := first + i * 4
		var b := first + (i + 1) % MeshBatch.SEGMENTS * 4
		for band in 3:
			var near := a + band
			var far := b + band
			batch.indices.append_array(
				PackedInt32Array([near, near + 1, far + 1, near, far + 1, far])
			)
