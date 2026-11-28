class_name ProjectileArt
extends RefCounted
## Shared models for missiles on both sides. The trajectory supplies the angle and position.

const AMMO := SiegeShot.Payload
const ATLAS := preload("res://assets/art/fx/projectiles.png")
const CELL := Vector2(128, 64)
const COLUMNS: int = 4
const SIZES: Array[Vector2] = [
	Vector2(21, 10),
	Vector2(20, 10),
	Vector2(38, 18),
	Vector2(17, 8.5),
	Vector2(32, 16),
	Vector2(34, 17),
	Vector2(30, 15),
	Vector2(30, 15),
	Vector2(25, 12),
	Vector2(26, 13),
	Vector2(26, 13),
	Vector2(26, 13),
	Vector2(18, 9),
]
const TUMBLING: Array[SiegeShot.Payload] = [
	AMMO.STONE, AMMO.CANNONBALL, AMMO.MORTAR_SHELL, AMMO.TAR_POT, AMMO.GRENADE, AMMO.SLING_STONE
]


static func source(kind: SiegeShot.Payload) -> Rect2:
	return Rect2(Vector2(kind % COLUMNS, kind / COLUMNS) * CELL, CELL)


static func paint(
	canvas: Node2D,
	kind: SiegeShot.Payload,
	point: Vector2,
	velocity: Vector2,
	age: float,
	scale: float = 1.0,
	tint := Color.WHITE
) -> void:
	var size := SIZES[kind] * scale
	var anchor := Vector2(0.92 if kind in [AMMO.ARROW, AMMO.BOLT, AMMO.HEAVY_BOLT] else 0.53, 0.5)
	var angle := velocity.angle()
	if kind in TUMBLING:
		angle += age * 0.47
	canvas.draw_set_transform(point, angle)
	canvas.draw_texture_rect_region(ATLAS, Rect2(-size * anchor, size), source(kind), tint)
	canvas.draw_set_transform(Vector2.ZERO)
