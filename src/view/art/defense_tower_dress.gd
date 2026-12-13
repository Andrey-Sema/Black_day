class_name DefenseTowerDress
extends RefCounted
## Approved silhouettes for three specific profiles, not the families that share the old atlas.
## They keep the old art's origin and fit, so placement and picking do not move.

const STRUCTURES := preload("res://assets/art/fortress/grounded/defense_towers.png")
const SHADOWS := preload("res://assets/art/fortress/grounded/defense_tower_shadows.png")
const CELL := Vector2(360, 536)
const ABOVE_LEGACY: float = 37.0
## The original bolt fitting is registered eight pixels right and ten down in the new art.
const BOLT_EXIT := Vector2(323, 179)
const PROFILES: Array[StringName] = [&"watch", &"arrow", &"crossbow"]


static func cell_for(profile: StringName) -> int:
	return PROFILES.find(profile)


static func region(index: int, size: Vector2) -> Rect2:
	return Rect2(Vector2(index * size.x, 0.0), size)


static func body(legacy: Rect2, scale_y: float) -> Rect2:
	return Rect2(
		legacy.position - Vector2(0.0, ABOVE_LEGACY * scale_y),
		Vector2(legacy.size.x, CELL.y * scale_y)
	)


static func bolt_tip(legacy: Rect2, scale_y: float, foot_x: float, direction: float) -> Vector2:
	var pose := body(legacy, scale_y)
	var tip := pose.position + pose.size * (BOLT_EXIT / CELL)
	return BattleSpace.facing_x(tip, foot_x, direction)
