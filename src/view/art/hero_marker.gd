class_name HeroMarker
extends RefCounted
## High-contrast gold shield with a crown, readable at the overview zoom.

const GOLD := Color("f6cb6a")
const INK := Color("222721")


static func is_hero(unit: SimUnit, team: int) -> bool:
	return unit.team == team and unit.is_alive() and unit.def.has_tag(&"hero")


static func draw_on(canvas: CanvasItem, at: Vector2, size: float) -> void:
	var points := PackedVector2Array(
		[
			Vector2(-1, -0.79),
			Vector2(1, -0.79),
			Vector2(0.86, 0.30),
			Vector2(0.0, 1.0),
			Vector2(-0.86, 0.30)
		]
	)
	for i in points.size():
		points[i] = at + points[i] * size
	canvas.draw_colored_polygon(points, INK)
	points.append(points[0])
	canvas.draw_polyline(points, GOLD, maxf(1.0, size * 0.14), true)
	var crown := PackedVector2Array(
		[
			Vector2(-.66, -.39),
			Vector2(-.28, -.16),
			Vector2(0, -.55),
			Vector2(.28, -.16),
			Vector2(.66, -.39),
			Vector2(.49, .23),
			Vector2(-.49, .23)
		]
	)
	for i in crown.size():
		crown[i] = at + crown[i] * size
	canvas.draw_colored_polygon(crown, GOLD)
