class_name FortificationJoints
extends RefCounted
## Geometry for placing a perpendicular field wall flush with a standing curtain.


static func touches(works: FieldWorks, point: Vector2, across: bool) -> bool:
	if not across:
		return false
	var join := anchor(works, point)
	return join.is_finite() and absf(point.x - join.x) <= 0.1


static func anchor(works: FieldWorks, point: Vector2) -> Vector2:
	var wall := works.fortress
	var section := _nearby_section(wall, point)
	if section == null:
		return Vector2.INF
	var trim := works.catalog.number("field_wall_thickness") * 0.5
	if section.gate or section.hp <= 0 or not section.contains(point.y, trim):
		return Vector2.INF
	var center := wall.center(section).x
	var side := -1.0 if point.x < center else 1.0
	var depth := wall.half_width + works.catalog.number("field_wall_length") * 0.5
	return Vector2(center + side * depth, point.y)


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
