extends RefCounted
## The Crown and Star EVEN/ODD sheets include both edge details for an isolated hole.
## When the following wall is also breached, the trailing edge must use the low ALL sheet.
## FortressChunks._wall_row already observes both neighbours.

const DIRECTIONAL_ATLASES: Array[int] = [1, 2]


static func paint(
	wall: SiegeFortress, block: SiegeSegment, owned: Array[Rect2], walk_lift: float, draw: Callable
) -> void:
	var split := join(wall, block, walk_lift)
	for area in owned:
		if not is_finite(split):
			draw.call(area, false)
			continue
		var divided := parts(area, split)
		if divided[0].has_area():
			draw.call(divided[0], false)
		if divided[1].has_area():
			draw.call(divided[1], true)


static func join(wall: SiegeFortress, block: SiegeSegment, walk_lift: float) -> float:
	if wall.ring == null or wall.ring.shape_id not in DIRECTIONAL_ATLASES or not _ruined(block):
		return INF
	if block.index >= wall.segments.size() and wall.ring.run_of(block) != SiegeRing.REAR:
		return INF
	var previous := wall.segment(block.index - 1)
	var next := wall.segment(block.index + 1)
	if not wall.same_run(previous, block) or not wall.same_run(next, block):
		return INF
	if _ruined(previous) or not _ruined(next):
		return INF
	return (block.center() - wall.bounds.position.y) * BattleSpace.DEPTH - walk_lift


static func _ruined(block: SiegeSegment) -> bool:
	return block != null and (block.hp <= 0 or block.dismantled)


static func parts(area: Rect2, split: float) -> Array[Rect2]:
	var top := clampf(split - area.position.y, 0.0, area.size.y)
	return [
		Rect2(area.position, Vector2(area.size.x, top)),
		Rect2(area.position + Vector2(0.0, top), Vector2(area.size.x, area.size.y - top)),
	]
