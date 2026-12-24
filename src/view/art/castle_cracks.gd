class_name CastleCracks
extends RefCounted
## The cracks of a worn wall (CastleArt, FieldWorksArt).

const INK := Color(0.13, 0.1, 0.08, 0.85)
const EDGE := Color(0.95, 0.9, 0.78, 0.3)


## Cracks across the walk and the faces of a damaged module: the lower its health, the more.
static func module(canvas: Node2D, wall: SiegeFortress, block: SiegeSegment) -> void:
	var count := 2 if block.state() == SiegeSegment.State.DAMAGED else 5
	var area := wall.ring.rect(block) if block.index >= wall.segments.size() else Rect2()
	if not area.has_area():
		area = Rect2(
			wall.x - wall.half_width,
			block.band.x,
			wall.half_width * 2.0,
			block.band.y - block.band.x
		)
	across(canvas, area, wall.height, block.index, count)


## [param count] cracks across the walk on [param area], the same ones for the same seed.
static func across(canvas: Node2D, area: Rect2, height: float, roll_of: int, count: int) -> void:
	for k in count:
		var roll := hash([roll_of, k])
		var at := BattleSpace.project(
			(
				area.position
				+ area.size * Vector2(0.2 + roll % 61 / 100.0, 0.15 + (roll / 61) % 71 / 100.0)
			),
			height
		)
		var line := PackedVector2Array([at])
		var turn := float((roll / 7919) % 628) / 100.0
		for step in 4:
			roll = hash(roll)
			turn += (roll % 100 - 50) / 60.0
			line.append(line[-1] + Vector2.from_angle(turn) * Vector2(9.0, 6.0))
		canvas.draw_polyline(line, INK, 2.2, true)
		line = Transform2D(0.0, Vector2(1.0, 1.4)) * line
		canvas.draw_polyline(line, EDGE, 0.8, true)
