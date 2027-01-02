class_name MusicLibrary
extends RefCounted
## Every piece of music in the game and what the game itself plays when (data/music.json).
## The player's own order and playlists (MusicChoice) name pieces by these ids.

const PATH: String = "res://data/music.json"
const FOLDER: String = "res://assets/audio/"
const SCENES: Array[StringName] = [
	&"menu",
	&"calm",
	&"siege",
	&"alarm",
	&"evacuation",
	&"retreat",
	&"planning",
	&"personal",
	&"decision",
	&"victory",
	&"defeat"
]

var tracks: Dictionary[String, Track] = {}
## The ids in the file's order.
var order: PackedStringArray = []
var errors: PackedStringArray = []
var _scenes: Dictionary[StringName, PackedStringArray] = {}
var _endings: PackedStringArray = []


class Track:
	extends RefCounted
	var id: String
	var name: String
	var path: String
	var gain: float
	var _length: float = 0.0

	func stream() -> AudioStreamOggVorbis:
		return load(path) as AudioStreamOggVorbis

	## Seconds (read from the file once).
	func length() -> float:
		if _length <= 0.0:
			_length = stream().get_length()
		return _length


static func load_default() -> MusicLibrary:
	var library := MusicLibrary.new()
	library.read(DataConvert.parse_json(FileAccess.get_file_as_string(PATH)))
	return library


func read(data: Variant) -> void:
	if not data is Dictionary:
		errors.append("music: not an object")
		return
	var table: Dictionary = data
	for row: Variant in _list(table.get("tracks")):
		if row is Dictionary:
			_add(row as Dictionary)
	var scenes: Variant = table.get("scenes")
	var plan: Dictionary = scenes if scenes is Dictionary else {}
	for moment in SCENES:
		var listed := _list(plan.get(String(moment)))
		_scenes[moment] = known(listed)
		if _scenes[moment].is_empty() or _scenes[moment].size() != listed.size():
			errors.append("music: scene %s names no piece or an unknown one" % moment)
	_endings = known(_list(table.get("ending")))


## What the game plays in [param scene] (one of SCENES).
func scene(name: StringName) -> PackedStringArray:
	return _scenes.get(name, PackedStringArray())


## A scene that ends: its piece plays once, then it is quiet.
func ends(name: StringName) -> bool:
	var pieces := scene(name)
	return not pieces.is_empty() and pieces[0] in _endings


## The ids of [param ids] that are in the game: a saved list outlives a removed piece.
func known(ids: Array) -> PackedStringArray:
	var result := PackedStringArray()
	for id: Variant in ids:
		if tracks.has(str(id)):
			result.append(str(id))
	return result


func name_of(id: String) -> String:
	return tracks[id].name if tracks.has(id) else ""


func _add(row: Dictionary) -> void:
	var track := Track.new()
	track.id = str(row.get("id", ""))
	track.name = str(row.get("name", ""))
	track.path = FOLDER + str(row.get("file", ""))
	track.gain = DataConvert.to_float(row.get("gain"))
	if track.id.is_empty() or track.name.is_empty() or tracks.has(track.id):
		errors.append("music: a piece without a name or named twice: %s" % track.id)
	elif not ResourceLoader.exists(track.path):
		errors.append("music: no file %s" % track.path)
	else:
		tracks[track.id] = track
		order.append(track.id)


static func _list(value: Variant) -> Array:
	return value if value is Array else []
