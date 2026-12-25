class_name CountryScene
extends RefCounted
## The countryside of one story battle (data/scenes.json): season, woods, crops, ground cover
## and the set pieces that make the scene recognisable (a mill, a chapel, a harbour). Read by
## the view only; a scene without an entry, or a battle outside the story, gets "default".

enum FieldFinish { ORIGINAL, MILL_RILLS, BURNT_GROUND }
enum Landform { ORIGINAL, WATER, WORKS, SLOPE, GROVE }

const PATH: String = "res://data/scenes.json"
const SEASONS: Array[String] = ["summer", "autumn", "winter", "ash"]
const FORESTS: Array[String] = ["forest", "forest_pine", "forest_autumn", "crags"]
## Colour of a coast's bluffs (the ground shader's cliff_tone).
const CLIFFS: Dictionary[String, Color] = {
	"rock": Color(0.56, 0.53, 0.47),
	"chalk": Color(0.86, 0.85, 0.79),
}

static var _data: Dictionary = {}


class SetPiece:
	var kind: String
	var north: bool = true
	## Along the field from the gate (field px).
	var x: float = 0.0


var id: String = "default"
var season: String = "summer"
var forest: String = "forest"
var farms: PackedStringArray = ["wheat", "furrows", "pasture"]
var cover: String = ""
var cover_share: float = 0.0
## Hand-mown summer meadow with a cart lane under the farmstead. View only.
var hay_meadow: bool = false
var brook: bool = false
var cliffs: String = "rock"
## Art grades are RGB multipliers, with projected extent and emphasis in shader data.
var landform := Landform.ORIGINAL
var landform_anchor := ""
var landform_turf := Vector3.ONE
var landform_earth := Vector3.ONE
var landform_strength := 0.0
var landform_reach := 1.0
var landform_plots := 0.0
var landform_woodline := 1.0
var sets: Array[SetPiece] = []
var field_finish := FieldFinish.ORIGINAL


static func named(scene_id: String) -> CountryScene:
	if _data.is_empty():
		var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(PATH))
		_data = raw if raw is Dictionary else {"default": {}}
	var base: Dictionary = _data.get("default", {})
	var scenes: Dictionary = _data.get("scenes", {})
	# "like": a scene that stands in another one's country.
	var like: Dictionary = _data.get("like", {})
	scene_id = str(like.get(scene_id, scene_id))
	var scene := CountryScene.new()
	scene._read(base)
	if scenes.has(scene_id):
		scene.id = scene_id
		var entry: Dictionary = scenes[scene_id]
		scene.sets = []
		scene._read(entry)
	return scene


## Every scene id with an entry of its own.
static func ids() -> PackedStringArray:
	named("default")
	var scenes: Dictionary = _data.get("scenes", {})
	return PackedStringArray(scenes.keys())


func _read(entry: Dictionary) -> void:
	season = str(entry.get("season", season))
	forest = str(entry.get("forest", forest))
	cover = str(entry.get("cover", cover))
	cover_share = DataConvert.to_float(entry.get("cover_share", cover_share))
	hay_meadow = DataConvert.to_bool(entry.get("hay_meadow", hay_meadow))
	brook = DataConvert.to_bool(entry.get("brook", brook))
	cliffs = str(entry.get("cliffs", cliffs))
	if entry.has("field_finish"):
		match str(entry["field_finish"]):
			"mill_rills":
				field_finish = FieldFinish.MILL_RILLS
			"burnt_ground":
				field_finish = FieldFinish.BURNT_GROUND
			_:
				field_finish = FieldFinish.ORIGINAL
	if entry.has("farms"):
		farms = PackedStringArray()
		for crop: Variant in entry["farms"]:
			farms.append(str(crop))
	var finish: Dictionary = entry.get("landform", {})
	if not finish.is_empty():
		_read_landform(finish)
	for raw: Variant in entry.get("sets", []):
		var item: Dictionary = raw if raw is Dictionary else {}
		var piece := SetPiece.new()
		piece.kind = str(item.get("kind", ""))
		piece.north = str(item.get("side", "north")) != "south"
		piece.x = DataConvert.to_float(item.get("x", 0))
		sets.append(piece)


func _read_landform(finish: Dictionary) -> void:
	match str(finish.get("style", "")):
		"water":
			landform = Landform.WATER
		"works":
			landform = Landform.WORKS
		"slope":
			landform = Landform.SLOPE
		"grove":
			landform = Landform.GROVE
		_:
			return
	landform_anchor = str(finish.get("anchor", ""))
	landform_turf = _grade(finish.get("turf", []))
	landform_earth = _grade(finish.get("earth", []))
	landform_strength = clampf(DataConvert.to_float(finish.get("strength"), 0.0), 0.0, 1.0)
	landform_reach = clampf(DataConvert.to_float(finish.get("reach"), 1.0), 0.75, 1.55)
	landform_plots = clampf(DataConvert.to_float(finish.get("plots"), 0.0), 0.0, 1.25)
	landform_woodline = clampf(DataConvert.to_float(finish.get("woodline"), 1.0), 1.0, 2.1)


static func _grade(value: Variant) -> Vector3:
	var rgb: Array = value if value is Array else []
	if rgb.size() != 3:
		return Vector3.ONE
	return Vector3(
		clampf(DataConvert.to_float(rgb[0], 1.0), 0.5, 1.5),
		clampf(DataConvert.to_float(rgb[1], 1.0), 0.5, 1.5),
		clampf(DataConvert.to_float(rgb[2], 1.0), 0.5, 1.5)
	)
