class_name FortificationJoints
extends RefCounted
## Geometry of field walls, their joints to standing curtains and safe exits for bodies.


static func wall_area(works: FieldWorks, point: Vector2, across: bool) -> Rect2:
	var attached := works.attached_section(point, across)
	if attached != null:
		var size := Vector2(works.fortress.half_width * 2.0, attached.band.y - attached.band.x)
		return Rect2(point - size * 0.5, size)
	var length := works.catalog.number("field_wall_length")
	var width := works.wall_thickness()
	var size := Vector2(length, width) if across else Vector2(width, length)
	return Rect2(point - size * 0.5, size)


## A pointer is rarely pixel-perfect. Close only sub-body gaps (or slight
## overlap) beside a second row or at an elbow. Never consume a walkable lane.
static func flush(works: FieldWorks, point: Vector2, across: bool) -> Vector2:
	var span := wall_area(works, point, across)
	var nearest := FieldWorks.SEALED_GAP * 0.5
	var result := point
	for wall in works.walls:
		var other := works.wall_rect(wall)
		var delta := point - wall.center
		var reach := (span.size + other.size) * 0.5
		for axis: int in [0, 1]:
			var gap := absf(delta[axis]) - reach[axis]
			var along := 1 - axis
			if absf(gap) >= nearest or absf(delta[along]) >= reach[along]:
				continue
			var snapped := point
			snapped[axis] -= gap * signf(delta[axis])
			var offset := absf(other.size[along] - span.size[along]) * 0.5
			if absf(absf(delta[along]) - offset) < FieldWorks.SEALED_GAP * 0.5:
				snapped[along] = wall.center[along] + signf(delta[along]) * offset
			if works.blocker(FieldWorks.WALL, snapped, across).is_empty():
				result = snapped
				nearest = absf(gap)
	return result


static func touches(works: FieldWorks, point: Vector2, across: bool) -> bool:
	if not across:
		return false
	var join := anchor(works, point)
	return join.is_finite() and point.distance_to(join) <= 0.1


static func anchor(works: FieldWorks, point: Vector2) -> Vector2:
	var wall := works.fortress
	var section := _nearby_section(wall, point)
	if section == null:
		return Vector2.INF
	var trim := works.wall_thickness() * 0.5
	# A full-width return on a short module has just one legal centre. Snap to it
	# inside this segment only; never snap a gate click to an adjacent curtain.
	var y := point.y
	if works.unified_walls:
		if section.dismantled or section.band.y - section.band.x < 2.0 * trim:
			return Vector2.INF
		y = clampf(y, section.band.x + trim, section.band.y - trim)
	if section.gate or section.hp <= 0 or not section.contains(y, trim):
		return Vector2.INF
	var center := wall.center(section).x
	var side := -1.0 if point.x < center else 1.0
	var depth := wall.half_width + works.catalog.number("field_wall_length") * 0.5
	return Vector2(center + side * depth, y)


static func _nearby_section(wall: SiegeFortress, point: Vector2) -> SiegeSegment:
	if wall.west_field:
		var west := wall.ring.rear_x
		if absf(point.x - west) < absf(point.x - wall.x):
			return wall.ring.rear_section_at(point.y)
	return wall.section_at(point.y)


## Close works are one obstruction; no soldier fits between them.
static func merge_obstructions(rects: Array[Rect2]) -> Array[Rect2]:
	var merged: Array[Rect2] = rects.duplicate()
	var joined := true
	while joined:
		joined = false
		for i in merged.size():
			for j in range(i + 1, merged.size()):
				if merged[i].grow(FieldWorks.SEALED_GAP).intersects(merged[j]):
					merged[i] = merged[i].merge(merged[j])
					merged.remove_at(j)
					joined = true
					break
			if joined:
				break
	return merged


## A formation can begin inside a newly built return. Its nearest exit may be
## the castle's solid face or the middle of another wall, not open ground.
static func push_out(works: FieldWorks, area: Rect2, point: Vector2, radius: float) -> Vector2:
	var fallback := _push_out(area, point)
	if not works.unified_walls or works.walls.is_empty() or _clear(works, point, fallback, radius):
		return fallback
	var best := fallback
	var distance := INF
	for edge in works.solids():
		var box := edge.grow(radius)
		if not box.has_point(point) and not box.intersects(area):
			continue
		var exits: Array[Vector2] = [
			Vector2(box.position.x - 0.01, point.y),
			Vector2(box.end.x + 0.01, point.y),
			Vector2(point.x, box.position.y - 0.01),
			Vector2(point.x, box.end.y + 0.01)
		]
		for candidate in exits:
			var cost := candidate.distance_squared_to(point)
			if cost < distance and _clear(works, point, candidate, radius):
				best = candidate
				distance = cost
	return best


static func _clear(works: FieldWorks, point: Vector2, at: Vector2, radius: float) -> bool:
	var wall := works.fortress
	if not wall.bounds.has_point(at) or not wall.ground_step(point, at, radius).is_equal_approx(at):
		return false
	for solid in works.solids():
		if solid.grow(radius).has_point(at):
			return false
	return true


static func _push_out(area: Rect2, point: Vector2) -> Vector2:
	var left := point.x - area.position.x
	var right := area.end.x - point.x
	var top := point.y - area.position.y
	var bottom := area.end.y - point.y
	var least := minf(minf(left, right), minf(top, bottom))
	if least == left:
		return Vector2(area.position.x - 0.01, point.y)
	if least == right:
		return Vector2(area.end.x + 0.01, point.y)
	if least == top:
		return Vector2(point.x, area.position.y - 0.01)
	return Vector2(point.x, area.end.y + 0.01)
