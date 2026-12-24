class_name CastleDamageMarks
extends RefCounted
## Low-contrast fallback masonry details for modules without authored damage.

const CHIP_INK := Color(0.17, 0.13, 0.09, 0.56)
const CHIP_EDGE := Color(0.84, 0.70, 0.54, 0.33)
const CHIP_WIDTH := 1.2


## Small chips in the surface of a fallback module, never a screen-wide fracture.
static func draw_marks(
	canvas: Node2D, area: Rect2, height: float, roll_of: int, count: int
) -> void:
	for k in count:
		var line := line_for(area, height, roll_of, k)
		if line.is_empty():
			continue
		canvas.draw_polyline(line, CHIP_INK, CHIP_WIDTH, true)
		line = Transform2D(0.0, Vector2(0.0, 0.8)) * line
		canvas.draw_polyline(line, CHIP_EDGE, 0.65, true)


## A deterministic mark remains within its own walk and grows no longer than 14 px.
static func line_for(area: Rect2, height: float, roll_of: int, mark: int) -> PackedVector2Array:
	var bounds := (
		Rect2(
			BattleSpace.project(area.position, height), area.size * Vector2(1.0, BattleSpace.DEPTH)
		)
		. grow(-2.0)
	)
	if not bounds.has_area():
		return PackedVector2Array()
	var roll := hash([roll_of, mark])
	var at := (
		bounds.position
		+ bounds.size * Vector2(0.28 + roll % 45 / 100.0, 0.30 + (roll / 45) % 41 / 100.0)
	)
	var line := PackedVector2Array([at])
	var turn := float((roll / 7919) % 628) / 100.0
	for step in 3:
		roll = hash(roll)
		turn += (roll % 100 - 50) / 72.0
		var tip := line[-1] + Vector2.from_angle(turn) * Vector2(4.6, 2.9)
		line.append(tip.clamp(bounds.position, bounds.end))
	return line
