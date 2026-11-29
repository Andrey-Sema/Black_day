class_name SpatialHash
extends RefCounted
## Uniform grid over the battlefield plane (x = along the field, y = depth) storing units.
## Pattern: "Spatial Partition". Cell size ~ 2x the most frequent query radius (body overlap).
## Stores unit references, and each unit remembers its own cell (SimUnit.grid_cell), so a
## move costs no extra lookups. Iteration order is deterministic: cells are scanned in a fixed
## order, units keep insertion order inside a cell.

const _EMPTY: Array[SimUnit] = []

var cell_size: float

var _cells: Dictionary[Vector2i, Array] = {}
var _count: int = 0
var _blue: Dictionary[Vector2i, Array] = {}
var _red: Dictionary[Vector2i, Array] = {}
var _other_teams: int = 0


func _init(p_cell_size: float) -> void:
	assert(p_cell_size > 0.0, "cell size must be positive")
	cell_size = p_cell_size


func cell_for(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / cell_size), floori(pos.y / cell_size))


func size() -> int:
	return _count


func has(unit: SimUnit) -> bool:
	return unit.in_grid


func insert(unit: SimUnit) -> void:
	assert(not unit.in_grid, "unit %d already in grid" % unit.id)
	unit.grid_cell = cell_for(unit.pos)
	unit.in_grid = true
	_bucket(_cells, unit.grid_cell).append(unit)
	if unit.team == 0:
		_bucket(_blue, unit.grid_cell).append(unit)
	elif unit.team == 1:
		_bucket(_red, unit.grid_cell).append(unit)
	else:
		_other_teams += 1
	_count += 1


## Call after changing unit.pos; only touches buckets when the cell actually changes.
func move(unit: SimUnit) -> void:
	var new_cell := cell_for(unit.pos)
	if new_cell == unit.grid_cell:
		return
	_remove_from_bucket(_cells, unit)
	_bucket(_cells, new_cell).append(unit)
	if unit.team == 0 or unit.team == 1:
		var cells := _blue if unit.team == 0 else _red
		_remove_from_bucket(cells, unit)
		_bucket(cells, new_cell).append(unit)
	unit.grid_cell = new_cell


func remove(unit: SimUnit) -> void:
	if not unit.in_grid:
		return
	_remove_from_bucket(_cells, unit)
	if unit.team == 0:
		_remove_from_bucket(_blue, unit)
	elif unit.team == 1:
		_remove_from_bucket(_red, unit)
	else:
		_other_teams -= 1
	unit.in_grid = false
	_count -= 1


## Appends every unit whose cell overlaps the circle. Broad phase only: callers must still
## check the exact distance.
func query_radius(center: Vector2, radius: float, out: Array[SimUnit]) -> void:
	_query(_cells, center, radius, out)


## Keep allied bodies out of the common two-team combat search. Other team layouts use
## the general grid and apply the caller's usual team filter.
func query_opponents(center: Vector2, radius: float, team: int, out: Array[SimUnit]) -> void:
	var cells := _cells
	if _other_teams == 0 and team in [0, 1]:
		cells = _red if team == 0 else _blue
	_query(cells, center, radius, out)


func _query(
	cells: Dictionary[Vector2i, Array], center: Vector2, radius: float, out: Array[SimUnit]
) -> void:
	var min_cell := cell_for(center - Vector2(radius, radius))
	var max_cell := cell_for(center + Vector2(radius, radius))
	for cy in range(min_cell.y, max_cell.y + 1):
		for cx in range(min_cell.x, max_cell.x + 1):
			var bucket: Array = cells.get(Vector2i(cx, cy), _EMPTY)
			if not bucket.is_empty():
				out.append_array(bucket)


## Buckets are typed like the query output: appending a typed Array[SimUnit] to another one
## is a plain copy, while an untyped bucket made the engine type-check every unit it copied
## (that check was half the cost of a query).
func _bucket(cells: Dictionary[Vector2i, Array], cell: Vector2i) -> Array:
	if not cells.has(cell):
		var bucket: Array[SimUnit] = []
		cells[cell] = bucket
	return cells[cell]


func _remove_from_bucket(cells: Dictionary[Vector2i, Array], unit: SimUnit) -> void:
	var cell := unit.grid_cell
	var bucket: Array = cells[cell]
	bucket.erase(unit)
	if bucket.is_empty():
		cells.erase(cell)
