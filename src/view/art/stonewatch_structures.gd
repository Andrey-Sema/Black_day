class_name StonewatchStructures
extends RefCounted
## Terrain shadows follow the intact rampart modules.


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
