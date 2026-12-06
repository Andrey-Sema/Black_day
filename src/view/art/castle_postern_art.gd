class_name CastlePosternArt
extends RefCounted
## The north wall's Blender-baked auxiliary door, and allied riders travelling to it.
## The convoy is drawn from event snapshots; it is not an attacking squad before arrival.

const ATLAS := preload("res://assets/art/fortress/march/ring_north_postern.png")
const DRAGOON := preload("res://assets/art/units/army/unit_dragoon_atlas.png")
const RIDERS: int = 7


static func gate(canvas: Node2D, foot: Vector2, opened: bool, light: Color) -> void:
	MarchFortress.stamp(canvas, int(opened), foot, MarchFortress.stone_tint(light), ATLAS)


static func paint_convoy(
	canvas: Node2D,
	wall: SiegeFortress,
	at: Vector2,
	previous: Vector2,
	tick: int,
	ordinal: int,
	light: Color
) -> void:
	if not at.is_finite():
		return
	var heading := Vector2.RIGHT
	if previous.is_finite() and previous.distance_squared_to(at) > 0.01:
		heading = previous.direction_to(at)
	var mirror := -1.0 if heading.x < -0.1 else 1.0
	var lateral := heading.orthogonal()
	var scale := Vector2.ONE * ArmySpriteCatalog.SCALE
	for rider in RIDERS:
		var trail := rider / 2
		var flank := float(rider % 2 * 2 - 1)
		var point := at - 12.0 * trail * heading + flank * 9.0 * lateral
		if wall.ring != null and absf(point.y - wall.ring.north_y) < wall.half_width:
			continue  # inside the passage, behind the masonry
		var foot := BattleSpace.project(point)
		var frame := (tick * 2 / 3 + ordinal * 3 + rider) % SliceRig.FRAMES
		var region := Rect2(
			Vector2(frame, ArmySpriteCatalog.GALLOP_ROW) * ArmySpriteCatalog.CELL,
			ArmySpriteCatalog.CELL
		)
		canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.25))
		canvas.draw_circle(Vector2.ZERO, 16.0, Color(0.07, 0.06, 0.04, 0.44))
		canvas.draw_set_transform(foot, 0.0, Vector2(mirror, 1.0))
		var body := Rect2(-ArmySpriteCatalog.FOOT * scale, ArmySpriteCatalog.CELL * scale)
		canvas.draw_texture_rect_region(DRAGOON, body, region, Color(light, 1.0))
	canvas.draw_set_transform(Vector2.ZERO)
