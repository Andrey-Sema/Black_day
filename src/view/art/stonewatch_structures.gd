class_name StonewatchStructures
extends RefCounted
## The landmark keep and the outer shadows of the modular rampart.

const KEEP := preload(TowerArt.ART + "keep.png")
const KEEP_SHADOW := preload(TowerArt.ART + "keep_shadow.png")
const SHADOW_FOOT := Vector2(312, 66)


static func keep(canvas: Node2D, objective: Vector2, light: Color) -> void:
	var foot := objective + Vector2(-30, 26)
	var size := KEEP.get_size()
	var pivot := Vector2(size.x * 0.5, size.y - 12.0)
	var scale := TowerArt.PIXEL_SCALE
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	canvas.draw_texture_rect(
		KEEP_SHADOW,
		TowerArt.rect(foot, KEEP_SHADOW.get_size(), SHADOW_FOOT, scale),
		false,
		Color(ink, light.a)
	)
	canvas.draw_texture_rect(
		KEEP, TowerArt.rect(foot, size, pivot, scale), false, Color(light, 1.0)
	)


static func rampart_shadows(canvas: Node2D, wall: SiegeFortress, light: Color) -> void:
	var ink := BattleLight.SHADOW_INK * Color(light, 1.0)
	for block in wall.segments:
		if block.passable():
			continue
		var start := BattleSpace.project(Vector2(wall.x + wall.half_width - 4.0, block.band.x))
		var end := BattleSpace.project(Vector2(wall.x + wall.half_width - 4.0, block.band.y))
		var span := wall.height * 0.94
		var rim := Vector2(span * 0.27, span * 0.06)
		var outer := Vector2(span, span * 0.24)
		var contact := Color(ink, 0.46 * light.a)
		var penumbra := Color(ink, 0.23 * light.a)
		_shadow_strip(canvas, start, end, rim, contact, penumbra)
		_shadow_strip(canvas, start + rim, end + rim, outer - rim, penumbra, Color(ink, 0.0))


static func _shadow_strip(
	canvas: Node2D, start: Vector2, end: Vector2, drift: Vector2, near: Color, far: Color
) -> void:
	canvas.draw_polygon(
		PackedVector2Array([start, end, end + drift, start + drift]),
		PackedColorArray([near, near, far, far])
	)
