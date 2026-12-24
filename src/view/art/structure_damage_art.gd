class_name StructureDamageArt
extends RefCounted
## Selects a painted stage from collected HP only. The renderer never owns damage or repair.

enum Stage { INTACT, LIGHT, HEAVY, RUIN }

const ROOT := "res://assets/art/damage/"
const SUFFIXES: Array[String] = ["", "_light.png", "_heavy.png", "_ruin.png"]


## Each landscape pins the textures used by its retained CanvasItems. A new world gets
## a fresh cache, so visiting another castle does not retain the old damage atlases.
class Cache:
	var textures: Dictionary[String, Texture2D] = {}
	var gate_images: Dictionary[String, Image] = {}
	var gate_valid: Dictionary[String, bool] = {}
	var gate_cells: Dictionary[String, int] = {}
	var gate_patches: Dictionary[String, Texture2D] = {}


static var active: Cache
static var _standalone := Cache.new()
static var _paths: Dictionary[String, String] = {}
static var _families: Dictionary[String, bool] = {}
static var _variants: Dictionary[String, bool] = {}


static func stage(hp: int, maximum: int) -> Stage:
	if hp <= 0:
		return Stage.RUIN
	if hp >= maximum:
		return Stage.INTACT
	return Stage.LIGHT if hp > maximum - hp else Stage.HEAVY


## Ignore optional art in a key until that category actually has imported textures.
static func band(category: String, hp: int, maximum: int) -> int:
	if not _families.has(category):
		_families[category] = not ResourceLoader.list_directory(ROOT + category).is_empty()
	return stage(hp, maximum) if _families[category] else 0


static func has_texture(key: String, damage: Stage) -> bool:
	return not _texture_path(key, damage).is_empty()


## A trimmed texture is an AtlasTexture with transparent margins in the full original
## coordinate system. The GPU gets the crop; unchanged painter anchors and source rects
## still see the full logical extent.
static func _texture_path(key: String, damage: Stage) -> String:
	var png := ROOT + key + SUFFIXES[damage]
	if not _paths.has(png):
		var packed := png.get_basename() + ".tres"
		var path := ""
		if ResourceLoader.exists(packed, "Texture2D"):
			path = packed
		elif ResourceLoader.exists(png, "Texture2D"):
			path = png
		_paths[png] = path
	return _paths[png]


static func has_stages(key: String) -> bool:
	if not _variants.has(key):
		_variants[key] = (
			has_texture(key, Stage.LIGHT)
			or has_texture(key, Stage.HEAVY)
			or has_texture(key, Stage.RUIN)
		)
	return _variants[key]


## The replacement has exactly the original texture or original atlas cell's dimensions.
## Missing optional art and dimension mismatches must leave the old draw path unchanged.
static func texture(key: String, damage: Stage, expected: Vector2) -> Texture2D:
	if damage == Stage.INTACT:
		return null
	var cache := _standalone if active == null else active
	var path := ROOT + key + SUFFIXES[damage]
	if not cache.textures.has(path):
		var found: Texture2D
		var source := _texture_path(key, damage)
		if not source.is_empty():
			found = load(source) as Texture2D
		cache.textures[path] = found
	var picture := cache.textures[path]
	return picture if picture != null and picture.get_size() == expected else null
