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
## Half-width of the flagstone strip in the side-wall bake (bake_gatehouse.py).
const RETURN_DECK_HALF: float = 13.2


static func project(point: Vector2, elevation: float = 0.0) -> Vector2:
	return PROJECTION * point - Vector2(0.0, elevation * HEIGHT)


## Reflect a projected point in the vertical line through its ground anchor.
static func facing_x(point: Vector2, pivot_x: float, bearing: float) -> Vector2:
	return Vector2(pivot_x + (point.x - pivot_x) * bearing, point.y)


static func unit_position(unit: SimUnit, alpha: float) -> Vector2:
	return project(unit.prev_pos.lerp(unit.pos, alpha), unit.z)


## The combat slots stay spaced across the masonry. On the horizontal returns, put
## their drawn feet on the flagstones, not on the low shoulders next to the walk. In a castle
## drawn whole (CastleArt) the places are read off its picture and need no correction: a squad
## round a corner of its wall was drawn down the outer face (playtest 0.34.0).
static func rampart_deck_offset(unit: SimUnit, squad: SimSquad, wall: SiegeFortress) -> Vector2:
	if wall == null or wall.ring == null or squad == null or squad.wall_modules.is_empty():
		return Vector2.ZERO
	if wall.ring.shape_id != 0 or FieldRamparts.is_field(squad.wall_section):
		return Vector2.ZERO
	var section := wall.segment(squad.wall_section)
	if section == null or is_zero_approx(wall.outward(section).y):
		return Vector2.ZERO
	var from_center := unit.pos.y - wall.center(section).y
	var slot_half := wall.half_width * 0.5
	var drawn_half := minf(slot_half, RETURN_DECK_HALF - 1.0)
	return Vector2(0.0, from_center * (drawn_half / slot_half - 1.0))


## The screen box a soldier is drawn in, from just below the feet [param foot] to the head.
## Pointer picking uses it: the drawn figure, not the point under its feet, is what a player
## clicks or drags a box around.
static func body_rect(unit: SimUnit, foot: Vector2) -> Rect2:
	var half := maxf(unit.def.radius * 1.2, MIN_HALF_WIDTH)
	var height := RIDER_HEIGHT if unit.def.has_tag(&"cavalry") else BODY_HEIGHT
	return Rect2(foot.x - half, foot.y - height, half * 2.0, height + half * 0.4)
