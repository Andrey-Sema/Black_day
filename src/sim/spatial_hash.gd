class_name SpatialHash
extends RefCounted
## Uniform grid over the battlefield plane (x = along the field, y = depth) storing unit ids.
## Pattern: "Spatial Partition". Cell size should be >= the most common query radius.
## Iteration order is deterministic: cells are scanned in a fixed order and ids keep
## insertion order inside a cell.

const _EMPTY: Array = []

var cell_size: float

var _cells: Dictionary[Vector2i, Array] = {}
var _cell_of: Dictionary[int, Vector2i] = {}


func _init(p_cell_size: float) -> void:
	assert(p_cell_size > 0.0, "cell size must be positive")
	cell_size = p_cell_size


func cell_for(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / cell_size), floori(pos.y / cell_size))


func size() -> int:
	return _cell_of.size()


func has(id: int) -> bool:
	return _cell_of.has(id)


func insert(id: int, pos: Vector2) -> void:
	assert(not _cell_of.has(id), "id %d already in grid" % id)
	var cell := cell_for(pos)
	_cell_of[id] = cell
	_bucket(cell).append(id)


## Moves an id; only touches buckets when the cell actually changes.
func move(id: int, pos: Vector2) -> void:
	var old_cell: Vector2i = _cell_of[id]
	var new_cell := cell_for(pos)
	if old_cell == new_cell:
		return
	_remove_from_bucket(id, old_cell)
	_cell_of[id] = new_cell
	_bucket(new_cell).append(id)


func remove(id: int) -> void:
	if not _cell_of.has(id):
		return
	_remove_from_bucket(id, _cell_of[id])
	_cell_of.erase(id)


## Appends to [param out] every id whose cell overlaps the circle. Callers must still check
## the exact distance: this is a broad phase only.
func query_radius(center: Vector2, radius: float, out: Array[int]) -> void:
	var min_cell := cell_for(center - Vector2(radius, radius))
	var max_cell := cell_for(center + Vector2(radius, radius))
	for cy in range(min_cell.y, max_cell.y + 1):
		for cx in range(min_cell.x, max_cell.x + 1):
			var bucket: Array = _cells.get(Vector2i(cx, cy), _EMPTY)
			for id: int in bucket:
				out.append(id)


func _bucket(cell: Vector2i) -> Array:
	if not _cells.has(cell):
		_cells[cell] = []
	return _cells[cell]


func _remove_from_bucket(id: int, cell: Vector2i) -> void:
	var bucket: Array = _cells[cell]
	bucket.erase(id)
	if bucket.is_empty():
		_cells.erase(cell)
