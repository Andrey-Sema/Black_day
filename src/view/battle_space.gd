class_name BattleSpace
extends RefCounted
## Shared projection for the battlefield, elevated troops and pointer hit testing.

const DEPTH: float = 0.66
const HEIGHT: float = 0.75
const PROJECTION := Transform2D(Vector2.RIGHT, Vector2(0.0, DEPTH), Vector2.ZERO)


static func project(point: Vector2, elevation: float = 0.0) -> Vector2:
	return PROJECTION * point - Vector2(0.0, elevation * HEIGHT)


static func unit_position(unit: SimUnit, alpha: float) -> Vector2:
	return project(unit.prev_pos.lerp(unit.pos, alpha), unit.z)
