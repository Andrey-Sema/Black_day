class_name GroundPosts
extends RefCounted
## Where several squads posted together stand (CampaignDeployment): a column along the front
## that keeps to the free ground round the click, or a line the player draws any way.

## A squad's middle keeps this far from a wall within the court (px): half its files fit.
const WALL_ROOM: float = 64.0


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
	var reach := CampaignDeployment.SPACING * 0.5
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


## [param count] posts along the line drawn from [param from] to [param to]; a line too short
## for them grows both ways from its middle.
static func line(wall: SiegeFortress, from: Vector2, to: Vector2, count: int) -> PackedVector2Array:
	var posts := PackedVector2Array()
	var middle := (from + to) * 0.5
	var along := from.direction_to(to) if not from.is_equal_approx(to) else Vector2.DOWN
	var length := maxf(from.distance_to(to), CampaignDeployment.SPACING * (count - 1))
	for index in count:
		var share := float(index) / (count - 1) - 0.5 if count > 1 else 0.0
		posts.append(CampaignDeployment.clamp_spot(wall, middle + along * length * share))
	return posts
