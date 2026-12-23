class_name CastleSides
extends RefCounted
## The four sides of a castle whose ring has a western field: which one a module of the wall or
## a place on the field belongs to. It only reads the fortress: the forecast, the minimap and
## the side buttons ask it.

enum { NORTH, EAST, SOUTH, WEST }
const NONE: int = -1
const COUNT: int = 4
const NAMES: Array[String] = ["North", "East", "South", "West"]


## Whether this battle has four sides to speak of.
static func known(world: SimWorld) -> bool:
	return world.siege != null and world.siege.fortress.west_field


static func of_section(wall: SiegeFortress, index: int) -> int:
	if index >= 0 and index < wall.segments.size():
		return EAST
	var piece := wall.ring.segment(index) if wall.ring != null else null
	if piece == null:
		return NONE
	match wall.ring.run_of(piece):
		SiegeRing.TOP:
			return NORTH
		SiegeRing.BOTTOM:
			return SOUTH
	return WEST


## The side of the field [param point] lies on, NONE within the walls. Past a corner the wall
## it lies farther from decides.
static func of_field(wall: SiegeFortress, point: Vector2) -> int:
	var best := NONE
	var farthest := 0.0
	for side in COUNT:
		var beyond := -depth(wall, side, point)
		if beyond > farthest:
			farthest = beyond
			best = side
	return best


## How far within the line of the wall of [param side] a point lies (negative: outside).
static func depth(wall: SiegeFortress, side: int, point: Vector2) -> float:
	match side:
		NORTH:
			return point.y - wall.ring.yard.position.y
		EAST:
			return wall.x - point.x
		SOUTH:
			return wall.ring.yard.end.y - point.y
	return point.x - wall.ring.rear_x


## The middle of the wall of [param side].
static func middle(wall: SiegeFortress, side: int) -> Vector2:
	var yard := wall.ring.yard
	match side:
		NORTH:
			return Vector2((wall.ring.rear_x + wall.x) * 0.5, yard.position.y)
		EAST:
			return Vector2(wall.x, yard.get_center().y)
		SOUTH:
			return Vector2((wall.ring.rear_x + wall.x) * 0.5, yard.end.y)
	return Vector2(wall.ring.rear_x, yard.get_center().y)


static func outward(side: int) -> Vector2:
	return [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT][side]


## The module of the wall of [param side] nearest to [param point].
static func section_near(wall: SiegeFortress, side: int, point: Vector2) -> SiegeSegment:
	match side:
		EAST:
			return wall.section_at(point.y)
		WEST:
			return wall.ring.rear_section_at(point.y)
	return wall.ring.side_section_at(point.x, side == NORTH)
