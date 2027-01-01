extends RefCounted
## Expanded charts reserve whole nonintersecting cells, keeping click targets
## independent of painted terrain and local-language caption lengths.


static func positions(
	bounds: Rect2, anchors: Dictionary, extent: Vector2, gap: float
) -> Dictionary:
	var pitch := extent + Vector2.ONE * gap
	var columns := floori((bounds.size.x + gap) / pitch.x)
	var rows := floori((bounds.size.y + gap) / pitch.y)
	if columns * rows < anchors.size() or columns <= 0 or rows <= 0:
		return {}
	var offset := (
		bounds.position + (bounds.size - Vector2(columns, rows) * pitch + Vector2.ONE * gap) * 0.5
	)
	var free: Array[Vector2] = []
	for row in rows:
		for column in columns:
			free.append(offset + Vector2(column, row) * pitch)
	var result := {}
	# Stable authored order; nearest available rect to the anchor, usually below it.
	for node: String in anchors:
		var target: Vector2 = anchors[node] + Vector2(0.0, extent.y * 0.5 + gap)
		var best := 0
		var distance := INF
		for i in free.size():
			var score := target.distance_squared_to(free[i] + extent * 0.5)
			if score < distance:
				distance = score
				best = i
		result[node] = free[best]
		free.remove_at(best)
	return result


static func near_anchors(placement: Dictionary, anchors: Dictionary, extent: Vector2) -> bool:
	if placement.is_empty():
		return false
	for node: String in anchors:
		var center: Vector2 = placement[node] + extent * 0.5
		if center.distance_to(anchors[node] as Vector2) > extent.y * 2.2:
			return false
	return true
