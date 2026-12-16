class_name MeshBatch
extends RefCounted
## Flat shapes (ellipses, rings, strokes, triangles) gathered into one triangle array: one
## draw call for all of them, where CanvasItem.draw_circle with antialiasing costs a polygon and
## a feathered outline each, and every one of them splits the sprites drawn around it into
## separate batches. Edges get a feather of FEATHER px that fades to clear, as antialiasing.

const FEATHER: float = 1.0
const SEGMENTS: int = 32

var points := PackedVector2Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()


func is_empty() -> bool:
	return indices.is_empty()


## A filled ellipse round [param center]: [param radius] across, [param radius] *
## [param squash] up and down (a circle on the ground seen in the battle's projection).
func ellipse(center: Vector2, radius: float, color: Color, squash: float = 1.0) -> void:
	var first := points.size()
	_vertex(center, color)
	var faded := Color(color, 0.0)
	for i in SEGMENTS:
		var edge := _edge(center, radius, squash, i)
		_vertex(edge, color)
		_vertex(edge + _normal(squash, i) * FEATHER, faded)
	for i in SEGMENTS:
		var a := first + 1 + i * 2
		var b := first + 1 + (i + 1) % SEGMENTS * 2
		indices.append_array(PackedInt32Array([first, a, b, a, a + 1, b + 1, a, b + 1, b]))


## A ring [param width] px wide along the ellipse of [method ellipse] (the width is squashed
## with it, as a stroke drawn under the same transform was).
func ring(center: Vector2, radius: float, width: float, color: Color, squash: float = 1.0) -> void:
	var first := points.size()
	var faded := Color(color, 0.0)
	for i in SEGMENTS:
		var inner := _edge(center, radius - width * 0.5, squash, i)
		var outer := _edge(center, radius + width * 0.5, squash, i)
		var normal := _normal(squash, i) * FEATHER
		_vertex(inner - normal, faded)
		_vertex(inner, color)
		_vertex(outer, color)
		_vertex(outer + normal, faded)
	for i in SEGMENTS:
		var a := first + i * 4
		var b := first + (i + 1) % SEGMENTS * 4
		for band in 3:
			var near := a + band
			var far := b + band
			indices.append_array(PackedInt32Array([near, near + 1, far + 1, near, far + 1, far]))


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
