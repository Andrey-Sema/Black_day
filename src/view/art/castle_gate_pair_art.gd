class_name CastleGatePairArt
extends RefCounted
## The given near and far pieces overlap in projection, including in some ruined states.
## A composed image for every pair replaces the entire shared region exactly once.

const ROOT := StructureDamageArt.ROOT + "keeps/"
const LEVELS := 4
const CELLS := LEVELS * LEVELS
const SIZE_EPS := 1.0
static var _fallback := StructureDamageArt.Cache.new()


class Pair:
	var area: Rect2
	var cells: Array[Rect2] = []

	var _checked := Vector2.ZERO
	var _valid: bool = false

	func fits(texture: Texture2D) -> bool:
		if texture == null:
			return false
		var size := texture.get_size()
		if size != _checked:
			_checked = size
			var available := Rect2(Vector2.ZERO, size)
			_valid = cells.all(func(cell: Rect2) -> bool: return available.encloses(cell))
		return _valid


static func cell_index(near: int, far: int) -> int:
	return near * LEVELS + far


static func _path(id: int) -> String:
	return ROOT + "castle_%d_gate_pairs" % id


static func sheet(id: int) -> Texture2D:
	var path := _path(id) + ".png"
	var context := StructureDamageArt.active
	var cache := context if context != null else _fallback
	if not cache.textures.has(path):
		var texture: Texture2D
		if ResourceLoader.exists(path, "Texture2D"):
			texture = load(path) as Texture2D
		cache.textures[path] = texture
	return cache.textures[path]


static func read(id: int, density: float) -> Dictionary[String, Pair]:
	var out: Dictionary[String, Pair] = {}
	var path := _path(id) + ".json"
	if not FileAccess.file_exists(path):
		return out
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not raw is Dictionary:
		return out
	var document: Dictionary = raw
	return decode(document, density)


static func decode(document: Dictionary, density: float) -> Dictionary[String, Pair]:
	var out: Dictionary[String, Pair] = {}
	var raw_rows: Variant = document.get("gates")
	if not raw_rows is Dictionary:
		return out
	var rows: Dictionary = raw_rows
	for key: String in rows:
		var raw_row: Variant = rows[key]
		if not raw_row is Dictionary:
			continue
		var row: Dictionary = raw_row
		var pair := Pair.new()
		pair.area = _rect(row.get("world_rect"))
		var raw_cells: Variant = row.get("cells")
		if not raw_cells is Array:
			continue
		var cells: Array = raw_cells
		if not pair.area.has_area() or cells.size() != CELLS:
			continue
		var expected := pair.area.size * density
		for raw: Variant in cells:
			var cell := _rect(raw)
			if not _fits_cell(cell, expected, pair.cells):
				break
			pair.cells.append(cell)
		if pair.cells.size() == CELLS:
			out[key] = pair
	return out


static func _fits_cell(cell: Rect2, expected: Vector2, previous: Array[Rect2]) -> bool:
	if not cell.has_area() or cell.position.x < 0.0 or cell.position.y < 0.0:
		return false
	if absf(cell.size.x - expected.x) > SIZE_EPS or absf(cell.size.y - expected.y) > SIZE_EPS:
		return false
	return not previous.any(func(other: Rect2) -> bool: return other.intersects(cell))


static func _rect(raw: Variant) -> Rect2:
	if not raw is Array:
		return Rect2()
	var values: Array = raw
	if values.size() != 4:
		return Rect2()
	var pos := Vector2(DataConvert.to_float(values[0]), DataConvert.to_float(values[1]))
	var size := Vector2(DataConvert.to_float(values[2]), DataConvert.to_float(values[3]))
	if not pos.is_finite() or not size.is_finite():
		return Rect2()
	return Rect2(pos, size)
