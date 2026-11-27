class_name SiegeEffects
extends RefCounted
## The first two gunfire frames are brief. Smoke expands across the remaining six.

const MUZZLE := preload("res://assets/art/vfx/fx_arquebus_muzzle.png")
const FLAME := preload("res://assets/art/vfx/fx_siege_ram_flame.png")
const FRAMES: int = 8
const CELL: int = 128
const MUZZLE_LIFETIME: float = 0.84
const FLASH_TIME: float = 0.10


static func muzzle_index(age: float) -> int:
	if age < FLASH_TIME:
		return clampi(floori(2.0 * age / FLASH_TIME), 0, 1)
	return clampi(2 + floori(6.0 * inverse_lerp(FLASH_TIME, MUZZLE_LIFETIME, age)), 2, 7)


static func muzzle(canvas: Node2D, point: Vector2, direction: float, age: float) -> void:
	canvas.draw_set_transform(point, 0.0, Vector2(direction, 1.0))
	canvas.draw_texture_rect_region(
		MUZZLE, Rect2(-8.0, -27.0, 47.0, 47.0), frame_rect(muzzle_index(age))
	)
	canvas.draw_set_transform(Vector2.ZERO)


static func flame(canvas: Node2D, point: Vector2, tick: int, scale: float = 1.0) -> void:
	canvas.draw_texture_rect_region(
		FLAME,
		Rect2(point - Vector2(24.0, 54.0) * scale, Vector2(48.0, 48.0) * scale),
		frame_rect(tick % FRAMES)
	)


static func frame_rect(frame: int) -> Rect2:
	return Rect2(frame * CELL, 0, CELL, CELL)
