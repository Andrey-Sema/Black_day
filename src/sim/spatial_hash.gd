class_name SpatialHash
extends RefCounted
## Uniform grid over the battlefield plane (x = along the field, y = depth) storing units.
## Pattern: "Spatial Partition". Cell size ~ 2x the most frequent query radius (body overlap).
## Stores unit references, and each unit remembers its own cell (SimUnit.grid_cell), so a
## move costs no extra lookups. Iteration order is deterministic: cells are scanned row by row
## (y, then x), units keep insertion order inside a cell.
##
## Cells over the battlefield ([param area] in the constructor) live in flat arrays indexed by
## row * width + column. Looking a cell up in a Dictionary[Vector2i] was most of the cost of a
## query (a soldier's target search scans up to 16 cells). Bodies are clamped to the field, so
## cells outside it are rare; they fall back to dictionaries. While no body stands outside, a
## query skips the cells outside the block outright: they are empty, so the result and its
## order are the same as a scan of every cell.

const _EMPTY: Array[SimUnit] = []
## Larger areas keep only dictionaries (a 64 px grid over 16 km² would be wasted memory).
const MAX_DENSE_CELLS: int = 65536

var cell_size: float
var target_mirror: TargetMirror

var _count: int = 0
var _other_teams: int = 0
# The dense block covers cells [_left, _left + _columns) x [_top, _top + _rows).
var _left: int = 0
var _top: int = 0
var _columns: int = 0
var _rows: int = 0
var _all: Array[Array] = []
var _blue: Array[Array] = []
var _red: Array[Array] = []
# Cells outside the block.
var _all_out: Dictionary[Vector2i, Array] = {}
var _blue_out: Dictionary[Vector2i, Array] = {}
var _red_out: Dictionary[Vector2i, Array] = {}
var _outside: int = 0  ## bodies currently in cells outside the block


## [param area]: the region bodies normally stay in (the battlefield). Empty means no dense
## block: every cell then lives in a dictionary (slower, same results).
func _init(p_cell_size: float, area: Rect2 = Rect2()) -> void:
	assert(p_cell_size > 0.0, "cell size must be positive")
	cell_size = p_cell_size
	if not area.has_area():
		return
	var first := cell_for(area.position)
	var last := cell_for(area.end)
	var columns := last.x - first.x + 1
	var rows := last.y - first.y + 1
	if columns * rows > MAX_DENSE_CELLS:
		return
	_left = first.x
	_top = first.y
	_columns = columns
	_rows = rows
	for layer: Array[Array] in [_all, _blue, _red]:
		layer.resize(columns * rows)
		layer.fill(_EMPTY)  # a cell gets a bucket of its own with its first body (_fill)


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
	if target_mirror != null:
		unit.target_mirror = weakref(target_mirror)
		unit.soldier_dirty = true  # a new mirror row knows none of his soldier fields
		target_mirror.mark(unit)
	_add(unit, unit.grid_cell)
	if unit.team != 0 and unit.team != 1:
		_other_teams += 1
	_count += 1


## Call after changing unit.pos; only touches buckets when the cell actually changes.
## [param mirrored]: the native mirror already holds the new position (SoldierBatch).
func move(unit: SimUnit, mirrored: bool = false) -> void:
	if target_mirror != null and not mirrored:
		target_mirror.move(unit)
	var new_cell := cell_for(unit.pos)
	if new_cell == unit.grid_cell:
		return
	_take(unit, unit.grid_cell)
	_add(unit, new_cell)
	unit.grid_cell = new_cell


func remove(unit: SimUnit) -> void:
	if not unit.in_grid:
		return
	_take(unit, unit.grid_cell)
	if unit.team != 0 and unit.team != 1:
		_other_teams -= 1
	unit.in_grid = false
	if target_mirror != null:
		target_mirror.mark(unit)
		unit.target_mirror = null
	_count -= 1


## Appends every unit whose cell overlaps the circle. Broad phase only: callers must still
## check the exact distance.
func query_radius(center: Vector2, radius: float, out: Array[SimUnit]) -> void:
	_query(_all, _all_out, center, radius, out)


## Keep allied bodies out of the common two-team combat search. Other team layouts use
## the general grid and apply the caller's usual team filter.
func query_opponents(center: Vector2, radius: float, team: int, out: Array[SimUnit]) -> void:
	if _other_teams != 0 or (team != 0 and team != 1):
		_query(_all, _all_out, center, radius, out)
	elif team == 0:
		_query(_red, _red_out, center, radius, out)
	else:
		_query(_blue, _blue_out, center, radius, out)


func _query(
	dense: Array[Array],
	sparse: Dictionary[Vector2i, Array],
	center: Vector2,
	radius: float,
	out: Array[SimUnit]
) -> void:
	# Same arithmetic as ever (Vector2 is single precision): computing the corners in doubles
	# would round some edges into the neighbouring cell and reorder the result.
	var min_cell := cell_for(center - Vector2(radius, radius))
	var max_cell := cell_for(center + Vector2(radius, radius))
	var min_x := min_cell.x
	var min_y := min_cell.y
	var max_x := max_cell.x
	var max_y := max_cell.y
	if _outside == 0:
		# Every body is inside the block: scan only its part of the rectangle.
		var x0 := maxi(min_x - _left, 0)
		var x1 := mini(max_x - _left, _columns - 1)
		var y0 := maxi(min_y - _top, 0)
		var y1 := mini(max_y - _top, _rows - 1)
		for row in range(y0, y1 + 1):
			var base := row * _columns
			for index in range(base + x0, base + x1 + 1):
				var bucket: Array = dense[index]
				if not bucket.is_empty():
					out.append_array(bucket)
		return
	for cy in range(min_y, max_y + 1):
		var row := cy - _top
		for cx in range(min_x, max_x + 1):
			var column := cx - _left
			var bucket: Array
			if row >= 0 and row < _rows and column >= 0 and column < _columns:
				bucket = dense[row * _columns + column]
			else:
				bucket = sparse.get(Vector2i(cx, cy), _EMPTY)
			if not bucket.is_empty():
				out.append_array(bucket)


## Flat index of [param cell] in the dense block, or -1 outside it.
func _index(cell: Vector2i) -> int:
	var column := cell.x - _left
	var row := cell.y - _top
	if row < 0 or row >= _rows or column < 0 or column >= _columns:
		return -1
	return row * _columns + column


func _add(unit: SimUnit, cell: Vector2i) -> void:
	var index := _index(cell)
	if index >= 0:
		_fill(_all, index, unit)
		if unit.team == 0:
			_fill(_blue, index, unit)
		elif unit.team == 1:
			_fill(_red, index, unit)
		return
	_outside += 1
	_bucket(_all_out, cell).append(unit)
	if unit.team == 0:
		_bucket(_blue_out, cell).append(unit)
	elif unit.team == 1:
		_bucket(_red_out, cell).append(unit)


## A new battle opens with every cell on the shared empty bucket: making thousands of arrays
## was most of the cost of a new world, and every fortification order makes one.
static func _fill(layer: Array[Array], index: int, unit: SimUnit) -> void:
	var bucket: Array = layer[index]
	if bucket.is_read_only():
		var first: Array[SimUnit] = [unit]
		layer[index] = first
	else:
		bucket.append(unit)


func _take(unit: SimUnit, cell: Vector2i) -> void:
	var index := _index(cell)
	if index >= 0:
		_all[index].erase(unit)
		if unit.team == 0:
			_blue[index].erase(unit)
		elif unit.team == 1:
			_red[index].erase(unit)
		return
	_outside -= 1
	_drop(_all_out, cell, unit)
	if unit.team == 0:
		_drop(_blue_out, cell, unit)
	elif unit.team == 1:
		_drop(_red_out, cell, unit)


## Buckets are typed like the query output: appending a typed Array[SimUnit] to another one
## is a plain copy, while an untyped bucket made the engine type-check every unit it copied
## (that check was half the cost of a query).
static func _bucket(cells: Dictionary[Vector2i, Array], cell: Vector2i) -> Array:
	if not cells.has(cell):
		var bucket: Array[SimUnit] = []
		cells[cell] = bucket
	return cells[cell]


static func _drop(cells: Dictionary[Vector2i, Array], cell: Vector2i, unit: SimUnit) -> void:
	var bucket: Array = cells[cell]
	bucket.erase(unit)
	if bucket.is_empty():
		cells.erase(cell)
