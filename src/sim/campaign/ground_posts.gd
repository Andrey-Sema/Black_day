class_name GroundPosts
extends RefCounted
## The free ground round a click in the court: squads posted together (PostBlocks) stay on
## their side of the walls that stand within the castle.

## A squad's front keeps this far from such a wall (px).
const WALL_ROOM: float = 30.0


## The grounds of the walls that stand within the castle.
static func walls_of(works: FieldWorks) -> Array[Rect2]:
	var grounds: Array[Rect2] = []
	for wall in works.walls:
		if wall.hp > 0:
			grounds.append(works.wall_rect(wall))
	return grounds


## [param field] cut down to the lane between the [param walls] north and south of
## [param point]: a column longer than it goes on in the next file, not over the wall.
static func lane(field: Rect2, point: Vector2, walls: Array[Rect2]) -> Rect2:
	var top := field.position.y
	var bottom := field.end.y
	var reach := WALL_ROOM
	for wall in walls:
		if point.x < wall.position.x - reach or point.x > wall.end.x + reach:
			continue
		if point.y >= wall.get_center().y:
			top = maxf(top, wall.end.y + WALL_ROOM)
		else:
			bottom = minf(bottom, wall.position.y - WALL_ROOM)
	if bottom < top:
		var middle := clampf((top + bottom) * 0.5, field.position.y, field.end.y)
		top = middle
		bottom = middle
	return Rect2(field.position.x, top, field.size.x, bottom - top)
