class_name EnvironmentKit
extends RefCounted
## The Blender environment kit (tools/art/bake_environment.py): sprite sheets of trees, field
## props, fences and landmark buildings, baked by the walls' camera and light, two texture px
## per field px. kit.json names every cell; a cell's origin is the ground point under its prop.

const PATH: String = "res://assets/art/environment/"
const SHEETS: Array[String] = ["trees", "small", "fences", "buildings", "details", "props"]


class Sheet:
	var texture: Texture2D
	var columns: int = 1
	var cell := Vector2.ONE
	## The prop's ground point from the cell's top-left corner (field px).
	var foot := Vector2.ZERO
	var props: PackedStringArray = []


static var _sheets: Dictionary[String, Sheet] = {}


static func sheet(name: String) -> Sheet:
	if _sheets.is_empty():
		_load()
	return _sheets.get(name, null)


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


## The texture region of one cell (texture px, twice the field size).
static func region(entry: Sheet, cell: int) -> Rect2:
	var at := Vector2(cell % entry.columns, cell / entry.columns) * entry.cell * 2.0
	return Rect2(at, entry.cell * 2.0)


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
	canvas.draw_texture_rect_region(entry.texture, box, region(entry, cell), tint)


static func _load() -> void:
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(PATH + "kit.json"))
	var index: Dictionary = raw if raw is Dictionary else {}
	for name in SHEETS:
		var data: Dictionary = index.get(name, {})
		var entry := Sheet.new()
		entry.texture = load(PATH + name + ".png") as Texture2D
		entry.columns = maxi(1, DataConvert.to_int(data.get("columns", 1)))
		var cell: Array = data.get("cell", [1, 1])
		entry.cell = Vector2(DataConvert.to_float(cell[0]), DataConvert.to_float(cell[1]))
		var foot := DataConvert.to_float(data.get("foot", 0))
		entry.foot = Vector2(entry.cell.x * 0.5, entry.cell.y - foot)
		for prop: Variant in data.get("props", []):
			entry.props.append(str(prop))
		_sheets[name] = entry
