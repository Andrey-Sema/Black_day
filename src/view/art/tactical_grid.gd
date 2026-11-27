class_name TacticalGrid
extends RefCounted
## Square bases under selected soldiers: one 32-unit square under a footman, two along the
## heading under a rider. The squares follow the soldier's feet. They used to snap to a
## 32-unit grid painted over the whole field, so every selected soldier's base jumped from
## cell to cell as he walked, and the grid made the meadow look like graph paper.

const STEP := 32.0
const SIZE := Vector2(STEP, STEP)


static func footprint(point: Vector2, cavalry: bool, facing: Vector2) -> Rect2:
	var square := Rect2(point - SIZE * 0.5, SIZE)
	if not cavalry:
		return square
	if absf(facing.y) > absf(facing.x):
		return square.grow_individual(0.0, STEP * 0.5, 0.0, STEP * 0.5)
	return square.grow_individual(STEP * 0.5, 0.0, STEP * 0.5, 0.0)


static func highlight(canvas: Node2D, area: Rect2) -> void:
	canvas.draw_rect(area.grow(-1.0), Color(0.95, 0.77, 0.38, 0.20))
	canvas.draw_rect(area.grow(-1.0), Color("f0ce81"), false, 1.6)
