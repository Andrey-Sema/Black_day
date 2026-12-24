class_name CastleGatePairArt
extends RefCounted
## The given near and far pieces overlap in projection, including in some ruined states.
## A composed image for every pair replaces the entire shared region exactly once.

const ROOT := StructureDamageArt.ROOT + "keeps/"
const LEVELS := 4
const CELLS := LEVELS * LEVELS
const SIZE_EPS := 1.0
const WALLS: Array[String] = ["intact", "light", "heavy", "even", "odd", "all"]
static var _fallback := StructureDamageArt.Cache.new()


class Pair:
	var area: Rect2
	var cells: Array[Rect2] = []
	var layered := false
	var directional_zero_caps := false
	var wall_cells: Dictionary[String, Rect2] = {}
	var visibility: Dictionary[String, String] = {}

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


## Only a complete layered set with the physically verified art contract opts in.
static func directional_caps_enabled(gates: Dictionary[String, Pair]) -> bool:
	if gates.is_empty():
		return false
	for pair: Pair in gates.values():
		if not pair.layered or not pair.directional_zero_caps:
			return false
	return true


## A null previous neighbor is a run boundary, not standing support.
static func directional_end_split(
	enabled: bool, previous: SiegeSegment, next: SiegeSegment, split: float
) -> float:
	if not enabled or previous == null or previous.hp <= 0 or previous.dismantled:
		return INF
	if next == null or (next.hp > 0 and not next.dismantled):
		return INF
	return split


## The standing preceding module supports the leading torn end; the trailing
## half beside the next ruin receives common short, grounded ALL fragments.
## Both callbacks draw their original separately composed actor masks.
static func draw_cap_partitions(
	owned: Array[Rect2], join: float, draw_upper: Callable, draw_lower: Callable
) -> void:
	for area in owned:
		var above := clampf(join - area.position.y, 0.0, area.size.y)
		if above > 0.0:
			draw_upper.call(Rect2(area.position, Vector2(area.size.x, above)))
		if above < area.size.y:
			draw_lower.call(
				Rect2(
					area.position + Vector2(0.0, above), Vector2(area.size.x, area.size.y - above)
				)
			)


## The four disjoint strips around the inner rectangle. Never cover a damaged tower twice.
static func remainder(outer: Rect2, cut: Rect2) -> Array[Rect2]:
	var a := outer.position
	var b := outer.end
	var c := cut.position
	var d := cut.end
	var out: Array[Rect2] = []
	for box: Rect2 in [
		Rect2(a.x, a.y, outer.size.x, c.y - a.y),
		Rect2(a.x, d.y, outer.size.x, b.y - d.y),
		Rect2(a.x, c.y, c.x - a.x, cut.size.y),
		Rect2(d.x, c.y, b.x - d.x, cut.size.y),
	]:
		if box.has_area():
			out.append(box)
	return out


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


static func read(id: int, density: float, whole := Rect2()) -> Dictionary[String, Pair]:
	var out: Dictionary[String, Pair] = {}
	var path := _path(id) + ".json"
	if not FileAccess.file_exists(path):
		return out
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not raw is Dictionary:
		return out
	var document: Dictionary = raw
	return decode(document, density, whole)


static func decode(
	document: Dictionary, density: float, whole := Rect2()
) -> Dictionary[String, Pair]:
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
		if whole.has_area() and not whole.encloses(pair.area):
			continue
		var expected := pair.area.size * density
		for raw: Variant in cells:
			var cell := _rect(raw)
			if not _fits_cell(cell, expected, pair.cells):
				break
			pair.cells.append(cell)
		if pair.cells.size() != CELLS:
			continue
		if document.has("layered"):
			if (
				DataConvert.to_int(document.get("layered")) != 1
				or not _decode_layers(pair, row, expected)
			):
				continue
			pair.layered = true
			# Only an authored set whose EVEN/ODD plans have a supported tall
			# leading end and common low trailing end opts into the split.
			var contract: Variant = document.get("zero_end_contract")
			pair.directional_zero_caps = (
				contract is String and contract == "previous_tall_next_low"
			)
		if pair.layered and not _independent(pair, out):
			return {}
		out[key] = pair
	return out


static func _independent(pair: Pair, others: Dictionary[String, Pair]) -> bool:
	for other: Pair in others.values():
		if pair.area.intersects(other.area):
			return false
		for actor: Rect2 in pair.cells:
			for occupied: Rect2 in other.cells:
				if actor.intersects(occupied):
					return false
		for wall: Rect2 in pair.wall_cells.values():
			for occupied: Rect2 in other.wall_cells.values():
				if wall.intersects(occupied):
					return false
	return true


static func _decode_layers(pair: Pair, row: Dictionary, expected: Vector2) -> bool:
	var wall_cells: Variant = row.get("wall_cells")
	var visibility: Variant = row.get("visibility")
	if not wall_cells is Dictionary or not visibility is Dictionary:
		return false
	var walls: Dictionary = wall_cells
	var masks: Dictionary = visibility
	var assigned: Array[Rect2] = []
	for actor: Rect2 in pair.cells:
		if actor.size != pair.cells[0].size or Rect2(Rect2i(actor)) != actor:
			return false
	for wall in WALLS:
		var cell := _rect(walls.get(wall))
		if not _fits_cell(cell, expected, assigned):
			return false
		if cell.size != pair.cells[0].size or Rect2(Rect2i(cell)) != cell:
			return false
		var encoded: Variant = masks.get(wall)
		if not encoded is String:
			return false
		var encoded_text: String = encoded
		if encoded_text.is_empty():
			return false
		pair.wall_cells[wall] = cell
		pair.visibility[wall] = encoded_text
		assigned.append(cell)
	return true


static func _cache() -> StructureDamageArt.Cache:
	return _fallback if StructureDamageArt.active == null else StructureDamageArt.active


static func _source_image(path: String, cache: StructureDamageArt.Cache) -> Image:
	if not cache.gate_images.has(path):
		var image: Image
		if ResourceLoader.exists(path, "Texture2D"):
			var texture := (
				ResourceLoader.load(path, "Texture2D", ResourceLoader.CACHE_MODE_IGNORE)
				as Texture2D
			)
			if texture != null:
				image = texture.get_image()
				if image != null and image.is_compressed():
					if image.decompress() != OK:
						image = null
				if image != null:
					image.convert(Image.FORMAT_RGBA8)
		cache.gate_images[path] = image
	return cache.gate_images[path]


## Validate all layer bounds and compressed masks once for each loaded pair, not per frame.
static func layers_available(id: int, gate: String, pair: Pair) -> bool:
	if not pair.layered:
		return false
	var cache := _cache()
	var key := "%d:%s" % [id, gate]
	if cache.gate_valid.has(key):
		return cache.gate_valid[key]
	var actors := _source_image(_path(id) + ".png", cache)
	var walls := _source_image(_path(id) + "_underlay.png", cache)
	cache.gate_valid[key] = _valid_layers(pair, actors, walls)
	return cache.gate_valid[key]


static func _valid_layers(pair: Pair, actors: Image, walls: Image) -> bool:
	if actors == null or walls == null:
		return false
	var actor_bounds := Rect2(Vector2.ZERO, actors.get_size())
	var wall_bounds := Rect2(Vector2.ZERO, walls.get_size())
	var size := Vector2i(pair.cells[0].size)
	for actor: Rect2 in pair.cells:
		if not actor_bounds.encloses(actor):
			return false
	for wall in WALLS:
		if not wall_bounds.encloses(pair.wall_cells[wall]):
			return false
		var expected := size.x * size.y * CELLS
		var decoded := Marshalls.base64_to_raw(pair.visibility[wall]).decompress(
			expected, FileAccess.COMPRESSION_DEFLATE
		)
		if decoded.size() != expected:
			return false
	return true


static func mixed_patch(id: int, gate: String, pair: Pair, wall: String, cell: int) -> Texture2D:
	if cell < 0 or cell >= CELLS or not pair.wall_cells.has(wall):
		return null
	if not layers_available(id, gate, pair):
		return null
	var cache := _cache()
	var key := "%d:%s:%s" % [id, gate, wall]
	if cache.gate_cells.get(key, -1) == cell:
		return cache.gate_patches.get(key)
	var actors := _source_image(_path(id) + ".png", cache)
	var walls := _source_image(_path(id) + "_underlay.png", cache)
	if actors == null or walls == null:
		return null
	var actor_rect := Rect2i(pair.cells[cell])
	var wall_rect := Rect2i(pair.wall_cells[wall])
	if actor_rect.size != wall_rect.size:
		return null
	if not Rect2i(Vector2i.ZERO, actors.get_size()).encloses(actor_rect):
		return null
	if not Rect2i(Vector2i.ZERO, walls.get_size()).encloses(wall_rect):
		return null
	var pixels := actor_rect.size.x * actor_rect.size.y
	var mask := Marshalls.base64_to_raw(pair.visibility[wall]).decompress(
		pixels * CELLS, FileAccess.COMPRESSION_DEFLATE
	)
	if mask.size() != pixels * CELLS:
		return null
	var front := actors.get_region(actor_rect).get_data()
	var back := walls.get_region(wall_rect).get_data()
	var rendered := compose(front, back, mask, cell * pixels)
	var image := Image.create_from_data(
		actor_rect.size.x, actor_rect.size.y, false, Image.FORMAT_RGBA8, rendered
	)
	var texture := ImageTexture.create_from_image(image)
	cache.gate_cells[key] = cell
	cache.gate_patches[key] = texture
	return texture


## Straight-alpha compositing with the per-pixel depth occlusion of the authored wall.
static func compose(
	front: PackedByteArray, back: PackedByteArray, mask: PackedByteArray, offset: int
) -> PackedByteArray:
	for i in range(back.size() / 4):
		var at := i * 4
		var alpha := roundi(front[at + 3] * (255 - mask[i + offset]) / 255.0)
		if alpha == 0:
			continue
		if alpha == 255 or back[at + 3] == 0:
			for channel in range(3):
				back[at + channel] = front[at + channel]
			back[at + 3] = alpha
			continue
		var b := back[at + 3] * (255 - alpha)
		var f := alpha * 255
		var coverage := f + b
		for channel in range(3):
			back[at + channel] = roundi(
				float(front[at + channel] * f + back[at + channel] * b) / coverage
			)
		back[at + 3] = roundi(coverage / 255.0)
	return back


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
