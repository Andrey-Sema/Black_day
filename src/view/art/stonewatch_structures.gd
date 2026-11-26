class_name StonewatchStructures
extends RefCounted
## Decorative relief on the real keep, wall sections and moat footprints.

const KEEP := preload("res://assets/art/fortress/stonewatch/keep.png")
const STONE := preload("res://assets/art/terrain/stonewatch/limestone.png")
const WATER := preload("res://assets/art/terrain/stonewatch/water.png")
const RIM := Color("6b7051")


static func keep(canvas: Node2D, objective: Vector2) -> void:
	var foot := objective + Vector2(-30, 26)
	var size := KEEP.get_size() * (210.0 / KEEP.get_width())
	for i in 3:
		var radius := 94.0 + i * 12.0
		canvas.draw_set_transform(foot + Vector2(18, -7), -0.12, Vector2(1.0, 0.32))
		canvas.draw_circle(Vector2.ZERO, radius, Color(0.14, 0.15, 0.10, 0.16))
	canvas.draw_set_transform(Vector2.ZERO)
	var rectangle := Rect2(foot - Vector2(size.x * 0.49, size.y), size)
	canvas.draw_texture_rect(KEEP, rectangle, false)


static func rampart_shadows(canvas: Node2D, wall: SiegeFortress) -> void:
	for block in wall.segments:
		if block.passable():
			continue
		var start := BattleSpace.project(Vector2(wall.x + wall.half_width - 4.0, block.band.x))
		var end := BattleSpace.project(Vector2(wall.x + wall.half_width - 4.0, block.band.y))
		var drift := Vector2(81.0, 14.0)
		var dark := Color(0.13, 0.16, 0.10, 0.44)
		var clear := Color(0.13, 0.16, 0.10, 0.0)
		canvas.draw_polygon(
			PackedVector2Array([start, end, end + drift, start + drift]),
			PackedColorArray([dark, dark, clear, clear])
		)


static func rampart_faces(canvas: Node2D, wall: SiegeFortress) -> void:
	for block in wall.segments:
		if block.passable():
			continue
		var edge := wall.x + wall.half_width - 4.0
		var far := BattleSpace.project(Vector2(edge, block.band.x), wall.height)
		var near := BattleSpace.project(Vector2(edge, block.band.y), wall.height)
		var height := wall.height * BattleSpace.HEIGHT
		var overhang := Vector2(23.0, height)
		var face := PackedVector2Array([far, near, near + overhang, far + overhang])
		var uvs := PackedVector2Array(
			[Vector2(0.15, 0.1), Vector2(0.65, 0.1), Vector2(0.65, 0.8), Vector2(0.15, 0.8)]
		)
		var sun := Color("95927c")
		var shade := Color("666958")
		canvas.draw_polygon(face, PackedColorArray([sun, sun, shade, shade]), uvs, STONE)
		canvas.draw_line(near, near + overhang, Color("373d32"), 1.8, true)


static func moat(canvas: Node2D, position: Vector2, radius: float, tick: int, frozen: bool) -> void:
	var spread := Vector2(radius, radius * BattleSpace.DEPTH)
	var outline := PackedVector2Array()
	var rim := PackedVector2Array()
	var uv := PackedVector2Array()
	for i in 32:
		var sample := Vector2.from_angle(TAU * i / 32.0)
		outline.append(position + sample * spread)
		rim.append(position + sample * (spread + Vector2(4, 3)))
		uv.append(Vector2(0.5, 0.5) + sample * 0.48)
	canvas.draw_colored_polygon(rim, RIM)
	var tint := Color.WHITE if not frozen else Color("cbdfea")
	canvas.draw_colored_polygon(outline, tint, uv, WATER)
	outline.append(outline[0])
	canvas.draw_polyline(outline, Color("30493c"), 2.0, true)
	if not frozen:
		for i in 3:
			var shift := sin(float(tick) * 0.063 + i * 2.0)
			var crest := position + Vector2(radius * 0.30 * shift, (i - 1) * spread.y * 0.47)
			var color := Color(0.68, 0.86, 0.77, 0.13 + 0.07 * shift)
			canvas.draw_line(crest - Vector2(11, 0), crest + Vector2(11, 0), color, 1.0, true)
