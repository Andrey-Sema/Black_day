class_name TacticalGrid
extends RefCounted
## Ground overlay and projected bases for selected soldiers.

const STEP := 32.0
const SIZE := Vector2(STEP, STEP)


static func paint(canvas: Node2D, camera: Rect2, bounds: Rect2) -> void:
	var area := (BattleSpace.PROJECTION * bounds).intersection(camera)
	if not area.has_area():
		return
	var zoom := canvas.get_global_transform_with_canvas().get_scale().x
	var fade := smoothstep(0.30, 0.75, zoom)
	var ink := Color(0.10, 0.14, 0.16, lerpf(0.035, 0.24, fade))
	var chalk := Color(0.89, 0.83, 0.60, lerpf(0.034, 0.13, fade))
	var width := 0.78 / maxf(0.35, zoom)
	for col in range(ceili(area.position.x / STEP), floori(area.end.x / STEP) + 1):
		var x := col * STEP
		canvas.draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), ink, width, true)
		canvas.draw_line(
			Vector2(x + width, area.position.y), Vector2(x + width, area.end.y), chalk, width, true
		)
	for row in range(ceili(area.position.y / STEP), floori(area.end.y / STEP) + 1):
		var y := row * STEP
		canvas.draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), ink, width, true)
		canvas.draw_line(
			Vector2(area.position.x, y + width), Vector2(area.end.x, y + width), chalk, width, true
		)


static func footprint(point: Vector2, cavalry: bool, facing: Vector2) -> Rect2:
	var cell := (point / STEP).floor() * STEP
	if not cavalry:
		return Rect2(cell, SIZE)
	if absf(facing.y) > absf(facing.x):
		return Rect2(cell - Vector2(0, STEP if facing.y < 0 else 0.0), Vector2(STEP, STEP * 2))
	return Rect2(cell - Vector2(STEP if facing.x < 0 else 0.0, 0), Vector2(STEP * 2, STEP))


static func highlight(canvas: Node2D, area: Rect2) -> void:
	canvas.draw_rect(area.grow(-1.0), Color(0.95, 0.77, 0.38, 0.20))
	canvas.draw_rect(area.grow(-1.0), Color("f0ce81"), false, 1.6)
