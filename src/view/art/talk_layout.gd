class_name TalkLayout
extends RefCounted
## Screen-space placement shared by speech bubbles of every style.

const GAP: float = 6.0
const SHIFT: float = 245.0
const CELL: float = 32.0
const COVER_COST: float = 2400.0
const LANES: Array[int] = [0, -1, 1, -2, 2]
const ROWS: Array[int] = [0, -1, -2, 1, 2, 3, 4]


static func place(
	anchor: Vector2,
	size: Vector2,
	bounds: Rect2,
	occupied: Array[Rect2],
	crowd: Dictionary[Vector2i, bool] = {}
) -> Rect2:
	if size.x > bounds.size.x or size.y > bounds.size.y:
		return Rect2()
	var preferred := anchor - Vector2(size.x * 0.5, size.y + GAP)
	var best := Rect2()
	var best_score := INF
	var stride := size + Vector2.ONE * GAP
	for row in ROWS:
		for lane in LANES:
			var at := preferred + Vector2(lane * stride.x * 0.67, row * stride.y)
			at = at.clamp(bounds.position, bounds.end - size)
			var cost := at.distance_squared_to(preferred)
			if cost >= minf(SHIFT * SHIFT, best_score):
				continue
			var candidate := Rect2(at, size)
			if not clear(candidate.grow(GAP * 0.5), occupied):
				continue
			var score := cost + _cover_cost(candidate, crowd)
			if score < best_score:
				best = candidate
				best_score = score
	return best


static func cell_of(point: Vector2) -> Vector2i:
	return Vector2i((point / CELL).floor())


## Sample both heights from the current interpolated feet, including between simulation ticks.
static func crowd_cells(
	drawn: Dictionary[int, Vector2], canvas: Transform2D, bounds: Rect2, head_height: float
) -> Dictionary[Vector2i, bool]:
	var crowd: Dictionary[Vector2i, bool] = {}
	var low := Vector2(0.0, head_height * 0.35)
	var high := Vector2(0.0, head_height * 0.7)
	for foot: Vector2 in drawn.values():
		var at := canvas * foot
		if bounds.has_point(at):
			crowd[Vector2i(((at - low) / CELL).floor())] = true
			crowd[Vector2i(((at - high) / CELL).floor())] = true
	return crowd


static func _cover_cost(rect: Rect2, crowd: Dictionary[Vector2i, bool]) -> float:
	if crowd.is_empty():
		return 0.0
	var first := cell_of(rect.position)
	var last := cell_of(rect.end)
	var covered := 0
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			covered += int(crowd.has(Vector2i(x, y)))
	return covered * COVER_COST


static func clear(rect: Rect2, occupied: Array[Rect2]) -> bool:
	for other in occupied:
		if rect.intersects(other):
			return false
	return true


## A short pointer can cross clear ground, but a panel or another bubble clips its route.
static func pointer_clear(from: Vector2, to: Vector2, occupied: Array[Rect2]) -> bool:
	var segment_bounds := Rect2(from.min(to), (from - to).abs()).grow(1.0)
	for rect in occupied:
		if not rect.intersects(segment_bounds):
			continue
		if rect.has_point(from) or rect.has_point(to):
			return false
		var top_right := Vector2(rect.end.x, rect.position.y)
		var bottom_left := Vector2(rect.position.x, rect.end.y)
		if (
			Geometry2D.segment_intersects_segment(from, to, rect.position, top_right) != null
			or Geometry2D.segment_intersects_segment(from, to, top_right, rect.end) != null
			or Geometry2D.segment_intersects_segment(from, to, rect.end, bottom_left) != null
			or Geometry2D.segment_intersects_segment(from, to, bottom_left, rect.position) != null
		):
			return false
	return true
