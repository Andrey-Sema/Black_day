class_name BattleSpace
extends RefCounted
## Shared projection for the battlefield, elevated troops and pointer hit testing.

const DEPTH: float = 0.66
const HEIGHT: float = 0.75
const PROJECTION := Transform2D(Vector2.RIGHT, Vector2(0.0, DEPTH), Vector2.ZERO)
## A soldier sprite stands this tall above its feet (px); riders are taller.
const BODY_HEIGHT: float = 46.0
const RIDER_HEIGHT: float = 62.0
## Narrowest pick box half-width (px): thin soldiers stay easy to click.
const MIN_HALF_WIDTH: float = 13.0


static func project(point: Vector2, elevation: float = 0.0) -> Vector2:
	return PROJECTION * point - Vector2(0.0, elevation * HEIGHT)


## Reflect a projected point in the vertical line through its ground anchor.
static func facing_x(point: Vector2, pivot_x: float, bearing: float) -> Vector2:
	return Vector2(pivot_x + (point.x - pivot_x) * bearing, point.y)


static func unit_position(unit: SimUnit, alpha: float) -> Vector2:
	return project(unit.prev_pos.lerp(unit.pos, alpha), unit.z)


## The screen box a soldier is drawn in, from just below the feet [param foot] to the head.
## Pointer picking uses it: the drawn figure, not the point under its feet, is what a player
## clicks or drags a box around.
static func body_rect(unit: SimUnit, foot: Vector2) -> Rect2:
	var half := maxf(unit.def.radius * 1.2, MIN_HALF_WIDTH)
	var height := RIDER_HEIGHT if unit.def.has_tag(&"cavalry") else BODY_HEIGHT
	return Rect2(foot.x - half, foot.y - height, half * 2.0, height + half * 0.4)
