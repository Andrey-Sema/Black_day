class_name SquadGrid
extends RefCounted
## Coarse grid of squad anchors over the battlefield. SimSquad's anchor setter keeps it
## current, so every write to an anchor (orders, siege placement, rallies) moves the squad
## here too. The squad target search (SquadAI._target_squad) asks it for the squads around its
## reach instead of scanning every enemy squad, an all-pairs cost on each retarget.
##
## That search takes the nearest candidate (the lowest id on a tie), so the order this grid
## returns squads in does not matter, only that no squad within the radius is missing.
## Anchors off the field are filed in the nearest edge cell: clamping is monotonic, so a query
## still covers them, and the caller checks the exact distance anyway.

const CELL: float = 256.0

var _left: int = 0
var _top: int = 0
var _columns: int = 1
var _rows: int = 1
var _cells: Array[Array] = []
var _count: int = 0


func _init(area: Rect2) -> void:
	var first := Vector2i(floori(area.position.x / CELL), floori(area.position.y / CELL))
	var last := Vector2i(floori(area.end.x / CELL), floori(area.end.y / CELL))
	_left = first.x
	_top = first.y
	_columns = maxi(1, last.x - first.x + 1)
	_rows = maxi(1, last.y - first.y + 1)
	_cells.resize(_columns * _rows)
	for i in _cells.size():
		var bucket: Array[SimSquad] = []
		_cells[i] = bucket


func size() -> int:
	return _count


func insert(squad: SimSquad) -> void:
	assert(squad.anchor_grid == null, "squad %d already in a grid" % squad.id)
	squad.anchor_cell = _index(squad.anchor)
	_cells[squad.anchor_cell].append(squad)
	squad.anchor_grid = weakref(self)
	_count += 1


func remove(squad: SimSquad) -> void:
	if squad.anchor_grid == null or squad.anchor_grid.get_ref() != self:
		return
	_cells[squad.anchor_cell].erase(squad)
	squad.anchor_grid = null
	squad.anchor_cell = -1
	_count -= 1


## Called by the anchor setter.
func move(squad: SimSquad) -> void:
	var cell := _index(squad.anchor)
	if cell == squad.anchor_cell:
		return
	_cells[squad.anchor_cell].erase(squad)
	_cells[cell].append(squad)
	squad.anchor_cell = cell


## Appends every squad whose cell overlaps the square around [param center] (any order).
func query(center: Vector2, radius: float, out: Array[SimSquad]) -> void:
	var x0 := _column(center.x - radius)
	var x1 := _column(center.x + radius)
	var y0 := _row(center.y - radius)
	var y1 := _row(center.y + radius)
	for row in range(y0, y1 + 1):
		var base := row * _columns
		for index in range(base + x0, base + x1 + 1):
			var bucket: Array = _cells[index]
			if not bucket.is_empty():
				out.append_array(bucket)


## Existence queries do not allocate candidate arrays or scan opponents across the map.
## The exact radius and front-side checks match the linear siege predicate.
func has_unmounted_opponent(
	center: Vector2, radius: float, team: int, min_x: float = -INF, max_x: float = INF
) -> bool:
	var x0 := _column(maxf(min_x, center.x - radius))
	var x1 := _column(minf(max_x, center.x + radius))
	var y0 := _row(center.y - radius)
	var y1 := _row(center.y + radius)
	var radius_sq := radius * radius
	for row in range(y0, y1 + 1):
		var base := row * _columns
		for index in range(base + x0, base + x1 + 1):
			var bucket: Array[SimSquad] = _cells[index]
			for other in bucket:
				if (
					other.team != team
					and other.wall_section < 0
					and not other.routed
					and other.anchor.x >= min_x
					and other.anchor.x <= max_x
					and other.anchor.distance_squared_to(center) < radius_sq
					and other.is_alive()
				):
					return true
	return false


func _index(pos: Vector2) -> int:
	return _row(pos.y) * _columns + _column(pos.x)


func _column(x: float) -> int:
	return clampi(floori(x / CELL) - _left, 0, _columns - 1)


func _row(y: float) -> int:
	return clampi(floori(y / CELL) - _top, 0, _rows - 1)
