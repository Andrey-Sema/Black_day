class_name EnvironmentKit
extends RefCounted
## The Blender environment kit (tools/art/bake_environment.py): sprite sheets of trees, field
## props, fences and landmark buildings, baked by the walls' camera and light, two texture px
## per field px. kit.json names every cell; a cell's origin is the ground point under its prop.
## A packed sheet (the painted village, tools/art/paint_village.py) gives every cell its own
## texture rect and foot instead of a grid, at its own texture px per field px.

const PATH: String = "res://assets/art/environment/"
## The shared atlas of every sheet and its kit.json entry (blocks: each sheet's corner).
const ATLAS: String = "atlas"
const SHEETS: Array[String] = [
	"trees",
	"small",
	"fences",
	"buildings",
	"landmarks",
	"details",
	"props",
	"village",
	"yard",
	"animals",
	"wilds",
]


class Sheet:
	var texture: Texture2D
	var columns: int = 1
	var cell := Vector2.ONE
	## The prop's ground point from the cell's top-left corner (field px).
	var foot := Vector2.ZERO
	var props: PackedStringArray = []
	## Per cell, where its moving parts sit (kind: smoke, glow, axle...) from the foot at size
	## 1, and its solid picture from the foot (field px); only sheets that bake them.
	var anchors: Array[Dictionary] = []
	var boxes: Array[Rect2] = []
	## Packed sheets: texture px per field px, each cell's texture rect and its foot from the
	## rect's top-left corner (field px). Empty for grid sheets.
	var scale: float = 2.0
	var rects: Array[Rect2] = []
	var feet: Array[Vector2] = []
	## Where the sheet lies in the shared atlas (texture px; zero on its own texture).
	var origin := Vector2.ZERO


static var _sheets: Dictionary[String, Sheet] = {}


static func sheet(name: String) -> Sheet:
	if _sheets.is_empty():
		_load()
	return _sheets.get(name, null)


## Where the [param kind] moving part of [param cell] sits from its foot at size 1
## (Vector2.INF: none).
static func anchor(entry: Sheet, cell: int, kind: String) -> Vector2:
	if entry == null or cell >= entry.anchors.size() or not entry.anchors[cell].has(kind):
		return Vector2.INF
	return entry.anchors[cell][kind]


## The solid picture of [param cell] from its foot at size 1 (empty when not baked).
static func bounds_of(entry: Sheet, cell: int) -> Rect2:
	if entry == null or cell >= entry.boxes.size():
		return Rect2()
	return entry.boxes[cell]


## Every cell of [param sheet_name] that bakes [param prop] (variants share a name).
static func cells(sheet_name: String, prop: String) -> PackedInt32Array:
	var found := PackedInt32Array()
	var entry := sheet(sheet_name)
	if entry == null:
		return found
	for index in entry.props.size():
		if entry.props[index] == prop:
			found.append(index)
	return found


## The texture region of one cell (texture px, twice the field size on a grid sheet).
static func region(entry: Sheet, cell: int) -> Rect2:
	if not entry.rects.is_empty():
		var rect := entry.rects[cell]
		rect.position += entry.origin
		return rect
	var at := Vector2(cell % entry.columns, cell / entry.columns) * entry.cell * 2.0
	return Rect2(at + entry.origin, entry.cell * 2.0)


## Draws one prop standing on [param foot] (projected px), [param size] times its baked size.
## Props are never mirrored: their light and shadow are baked from the west.
static func stamp(
	canvas: CanvasItem,
	entry: Sheet,
	cell: int,
	foot: Vector2,
	size: float = 1.0,
	tint := Color.WHITE
) -> void:
	var box := Rect2(foot - entry.foot * size, entry.cell * size)
	if not entry.rects.is_empty():
		box = Rect2(foot - entry.feet[cell] * size, entry.rects[cell].size / entry.scale * size)
	canvas.draw_texture_rect_region(entry.texture, box, region(entry, cell), tint)


static func _load() -> void:
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(PATH + "kit.json"))
	var index: Dictionary = raw if raw is Dictionary else {}
	# Every sheet in one texture (tools/art/pack_environment_atlas.py): the countryside's
	# props, trees and houses drawn in depth order then batch instead of a draw call at
	# every change of sheet (1500-2100 calls a frame on a whole locality before).
	var atlas: Dictionary = index.get(ATLAS, {})
	var blocks: Dictionary = atlas.get("blocks", {})
	var shared: Texture2D = null
	if not blocks.is_empty() and ResourceLoader.exists(PATH + ATLAS + ".png"):
		shared = load(PATH + ATLAS + ".png") as Texture2D
	for name in SHEETS:
		var data: Dictionary = index.get(name, {})
		var entry := Sheet.new()
		var block: Array = blocks.get(name, [])
		if shared != null and block.size() == 2:
			entry.texture = shared
			entry.origin = Vector2(DataConvert.to_float(block[0]), DataConvert.to_float(block[1]))
		else:
			entry.texture = load(PATH + name + ".png") as Texture2D
		entry.columns = maxi(1, DataConvert.to_int(data.get("columns", 1)))
		var cell: Array = data.get("cell", [1, 1])
		entry.cell = Vector2(DataConvert.to_float(cell[0]), DataConvert.to_float(cell[1]))
		var foot := DataConvert.to_float(data.get("foot", 0))
		entry.foot = Vector2(entry.cell.x * 0.5, entry.cell.y - foot)
		for prop: Variant in data.get("props", []):
			entry.props.append(str(prop))
		for spots: Variant in data.get("anchors", []):
			var points: Dictionary = {}
			if spots is Dictionary:
				for kind: Variant in spots:
					var at: Variant = (spots as Dictionary)[kind]
					if at is Array and (at as Array).size() == 2:
						var pair: Array = at
						points[str(kind)] = Vector2(
							DataConvert.to_float(pair[0]), DataConvert.to_float(pair[1])
						)
			entry.anchors.append(points)
		for bounds: Variant in data.get("boxes", []):
			var four: Array = bounds if bounds is Array else []
			if four.size() == 4:
				entry.boxes.append(
					Rect2(
						DataConvert.to_float(four[0]),
						DataConvert.to_float(four[1]),
						DataConvert.to_float(four[2]),
						DataConvert.to_float(four[3])
					)
				)
		entry.scale = maxf(1.0, DataConvert.to_float(data.get("scale", 2.0)))
		for spot: Variant in data.get("rects", []):
			var rect: Array = spot if spot is Array else []
			if rect.size() == 4:
				entry.rects.append(
					Rect2(
						DataConvert.to_float(rect[0]),
						DataConvert.to_float(rect[1]),
						DataConvert.to_float(rect[2]),
						DataConvert.to_float(rect[3])
					)
				)
		for spot: Variant in data.get("feet", []):
			var pair: Array = spot if spot is Array else []
			if pair.size() == 2:
				entry.feet.append(
					Vector2(DataConvert.to_float(pair[0]), DataConvert.to_float(pair[1]))
				)
		_sheets[name] = entry
