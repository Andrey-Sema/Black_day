class_name MeshBatch
extends RefCounted
## Flat shapes (ellipses, rings, strokes, triangles) gathered into one triangle array: one
## draw call for all of them, where CanvasItem.draw_circle with antialiasing costs a polygon and
## a feathered outline each, and every one of them splits the sprites drawn around it into
## separate batches. Edges get a feather of FEATHER px that fades to clear, as antialiasing.

const FEATHER: float = 1.0
const SEGMENTS: int = 32

## The cosine and sine of each segment's angle (_edge's), and the triangles of an ellipse and a
## ring from their first vertex: built once, where each shape took 64 trigonometric calls and an
## index array per segment (the battle's live layer adds some 25 shapes on every tick).
static var _cos := PackedFloat64Array()
static var _sin := PackedFloat64Array()
static var _ellipse_indices := PackedInt32Array()
static var _ring_indices := PackedInt32Array()
## _normal's results by squash.
static var _normals: Dictionary[float, PackedVector2Array] = {}

var points := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


func is_empty() -> bool:
	return indices.is_empty()


## A filled ellipse round [param center]: [param radius] across, [param radius] *
## [param squash] up and down (a circle on the ground seen in the battle's projection).
func ellipse(center: Vector2, radius: float, color: Color, squash: float = 1.0) -> void:
	_tables()
	var first := points.size()
	points.append(center)
	colors.append(color)
	var faded := Color(color, 0.0)
	var normals := _normals_of(squash)
	for i in SEGMENTS:
		var edge := center + Vector2(_cos[i] * radius, _sin[i] * radius * squash)
		points.append(edge)
		colors.append(color)
		points.append(edge + normals[i] * FEATHER)
		colors.append(faded)
	for index in _ellipse_indices:
		indices.append(first + index)


## A ring [param width] px wide along the ellipse of [method ellipse] (the width is squashed
## with it, as a stroke drawn under the same transform was).
func ring(center: Vector2, radius: float, width: float, color: Color, squash: float = 1.0) -> void:
	_tables()
	var first := points.size()
	var faded := Color(color, 0.0)
	var normals := _normals_of(squash)
	var near := radius - width * 0.5
	var far := radius + width * 0.5
	for i in SEGMENTS:
		var inner := center + Vector2(_cos[i] * near, _sin[i] * near * squash)
		var outer := center + Vector2(_cos[i] * far, _sin[i] * far * squash)
		var normal := normals[i] * FEATHER
		points.append(inner - normal)
		points.append(inner)
		points.append(outer)
		points.append(outer + normal)
		colors.append(faded)
		colors.append(color)
		colors.append(color)
		colors.append(faded)
	for index in _ring_indices:
		indices.append(first + index)


## A straight stroke from [param from] to [param to], [param width] px wide.
func stroke(from: Vector2, to: Vector2, width: float, color: Color) -> void:
	var along := to - from
	if along.is_zero_approx():
		return
	var side := along.orthogonal().normalized()
	var half := side * width * 0.5
	var feather := side * (width * 0.5 + FEATHER)
	var faded := Color(color, 0.0)
	var first := points.size()
	for end: Vector2 in [from, to]:
		_vertex(end - feather, faded)
		_vertex(end - half, color)
		_vertex(end + half, color)
		_vertex(end + feather, faded)
	for band in 3:
		var a := first + band
		var b := first + 4 + band
		indices.append_array(PackedInt32Array([a, a + 1, b + 1, a, b + 1, b]))


func triangle(a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
	var first := points.size()
	_vertex(a, color)
	_vertex(b, color)
	_vertex(c, color)
	indices.append_array(PackedInt32Array([first, first + 1, first + 2]))


## Adds the shapes to [param item] as one triangle array (nothing when empty).
func flush(item: RID) -> void:
	if not is_empty():
		RenderingServer.canvas_item_add_triangle_array(item, indices, points, colors)


func clear() -> void:
	points.clear()
	colors.clear()
	indices.clear()


func _vertex(point: Vector2, color: Color) -> void:
	points.append(point)
	colors.append(color)


static func _edge(center: Vector2, radius: float, squash: float, i: int) -> Vector2:
	var angle := TAU * i / SEGMENTS
	return center + Vector2(cos(angle) * radius, sin(angle) * radius * squash)


## The outward normal of a squashed ellipse at segment [param i], in screen px.
static func _normal(squash: float, i: int) -> Vector2:
	var angle := TAU * i / SEGMENTS
	return Vector2(cos(angle) * squash, sin(angle)).normalized()


static func _normals_of(squash: float) -> PackedVector2Array:
	var known: Variant = _normals.get(squash)
	if known != null:
		return known
	var normals := PackedVector2Array()
	for i in SEGMENTS:
		normals.append(_normal(squash, i))
	if _normals.size() < 64:
		_normals[squash] = normals
	return normals


static func _tables() -> void:
	if not _cos.is_empty():
		return
	for i in SEGMENTS:
		var angle := TAU * i / SEGMENTS
		_cos.append(cos(angle))
		_sin.append(sin(angle))
	for i in SEGMENTS:
		var a := 1 + i * 2
		var b := 1 + (i + 1) % SEGMENTS * 2
		_ellipse_indices.append_array(PackedInt32Array([0, a, b, a, a + 1, b + 1, a, b + 1, b]))
	for i in SEGMENTS:
		var a := i * 4
		var b := (i + 1) % SEGMENTS * 4
		for band in 3:
			var near := a + band
			var far := b + band
			_ring_indices.append_array(
				PackedInt32Array([near, near + 1, far + 1, near, far + 1, far])
			)
