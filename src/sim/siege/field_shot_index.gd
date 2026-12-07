class_name FieldShotIndex
extends RefCounted
## Broad phase for ground shots: static wall rectangles are rebuilt only after works change.
## The exact crossing still uses FieldWorks' segment/rectangle test and ignores broken walls.

const CELL_SIZE: float = 160.0

var _cells: Dictionary[Vector2i, Cell] = {}
var _revision: int = -1


func crossing(works: FieldWorks, origin: Vector2, target: Vector2) -> float:
	if _revision != works.revision:
		_rebuild(works)
	var low := _cell_at(origin.min(target))
	var high := _cell_at(origin.max(target))
	var first := 1.0
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var cell: Cell = _cells.get(Vector2i(x, y))
			if cell == null:
				continue
			for face in cell.walls:
				if face.wall.hp <= 0:
					continue
				var entry := FieldWorks._entry(face.area, origin, target)
				if entry >= 0.0:
					if entry == 0.0:
						return 0.0
					first = minf(first, entry)
	return first


func _rebuild(works: FieldWorks) -> void:
	_cells.clear()
	_revision = works.revision
	for wall in works.walls:
		var area := works.wall_rect(wall)
		var face := Face.new()
		face.wall = wall
		face.area = area
		var low := _cell_at(area.position)
		var high := _cell_at(area.end)
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var key := Vector2i(x, y)
				var cell: Cell = _cells.get(key)
				if cell == null:
					cell = Cell.new()
					_cells[key] = cell
				cell.walls.append(face)


static func _cell_at(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / CELL_SIZE), floori(point.y / CELL_SIZE))


class Face:
	var area: Rect2
	var wall: FieldWall


class Cell:
	var walls: Array[Face] = []
