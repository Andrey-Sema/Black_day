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

## Opt-in experiment; only two-team, fully dense queries use row occupancy.
static var opponent_row_bits_enabled: bool = false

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
var _mask_words: int = 0
var _blue_bits := PackedInt64Array()
var _red_bits := PackedInt64Array()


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
		for i in layer.size():
			var bucket: Array[SimUnit] = []
			layer[i] = bucket
	if opponent_row_bits_enabled:
		_mask_words = (columns + 31) >> 5
		_blue_bits.resize(_mask_words * rows)
		_red_bits.resize(_mask_words * rows)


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
		target_mirror.mark(unit)
	_add(unit, unit.grid_cell)
	if unit.team != 0 and unit.team != 1:
		_other_teams += 1
	_count += 1


## Call after changing unit.pos; only touches buckets when the cell actually changes.
func move(unit: SimUnit) -> void:
	if target_mirror != null:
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
	elif _mask_words != 0 and _outside == 0:
		_query_row_bits(
			_red if team == 0 else _blue,
			_red_bits if team == 0 else _blue_bits,
			center,
			radius,
			out
		)
	elif team == 0:
		_query(_red, _red_out, center, radius, out)
	else:
		_query(_blue, _blue_out, center, radius, out)


## Exact same corner rounding and row-major result order as [method _query].
## With no opponents in a row interval, skip its empty cells with one mask test.
func _query_row_bits(
	dense: Array[Array], bits: PackedInt64Array, center: Vector2, radius: float, out: Array[SimUnit]
) -> void:
	var lo := cell_for(center - Vector2(radius, radius))
	var hi := cell_for(center + Vector2(radius, radius))
	var x0 := maxi(lo.x - _left, 0)
	var x1 := mini(hi.x - _left, _columns - 1)
	var y0 := maxi(lo.y - _top, 0)
	var y1 := mini(hi.y - _top, _rows - 1)
	if x0 > x1 or y0 > y1:
		return
	var first := x0 >> 5
	var last := x1 >> 5
	if first == last:
		var shift := x0 & 31
		var limit := (1 << (x1 - x0 + 1)) - 1
		for row in range(y0, y1 + 1):
			var hits := (bits[row * _mask_words + first] >> shift) & limit
			var cell := row * _columns + x0
			while hits != 0:
				if (hits & 1) != 0:
					out.append_array(dense[cell])
				hits >>= 1
				cell += 1
		return
	for row in range(y0, y1 + 1):
		for word in range(first, last + 1):
			var start := maxi(x0, word << 5)
			var end := mini(x1, (word << 5) + 31)
			var limit := (1 << (end - start + 1)) - 1
			var hits := (bits[row * _mask_words + word] >> (start & 31)) & limit
			var cell := row * _columns + start
			while hits != 0:
				if (hits & 1) != 0:
					out.append_array(dense[cell])
				hits >>= 1
				cell += 1


func _mark_occupied(cell: Vector2i, team: int, occupied: bool) -> void:
	var column := cell.x - _left
	var word := (cell.y - _top) * _mask_words + (column >> 5)
	var bit := 1 << (column & 31)
	if team == 0:
		_blue_bits[word] = (_blue_bits[word] | bit) if occupied else (_blue_bits[word] & ~bit)
	else:
		_red_bits[word] = (_red_bits[word] | bit) if occupied else (_red_bits[word] & ~bit)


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
		_all[index].append(unit)
		if unit.team == 0:
			_blue[index].append(unit)
			if _mask_words != 0 and _blue[index].size() == 1:
				_mark_occupied(cell, 0, true)
		elif unit.team == 1:
			_red[index].append(unit)
			if _mask_words != 0 and _red[index].size() == 1:
				_mark_occupied(cell, 1, true)
		return
	_outside += 1
	_bucket(_all_out, cell).append(unit)
	if unit.team == 0:
		_bucket(_blue_out, cell).append(unit)
	elif unit.team == 1:
		_bucket(_red_out, cell).append(unit)


func _take(unit: SimUnit, cell: Vector2i) -> void:
	var index := _index(cell)
	if index >= 0:
		_all[index].erase(unit)
		if unit.team == 0:
			_blue[index].erase(unit)
			if _mask_words != 0 and _blue[index].is_empty():
				_mark_occupied(cell, 0, false)
		elif unit.team == 1:
			_red[index].erase(unit)
			if _mask_words != 0 and _red[index].is_empty():
				_mark_occupied(cell, 1, false)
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
