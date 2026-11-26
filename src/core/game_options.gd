class_name GameOptions
extends RefCounted

const PATH: String = "user://game-options.json"
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.30]

var language: String = "en"
var captions: bool = true
var color_safe: bool = false
var interface_scale: int = 1
var challenge: int = 0
var oaths: int = 0
var endless_record: int = 0
var _path: String = PATH


static func load_local(path: String = PATH) -> GameOptions:
	var result := GameOptions.new()
	result._path = path
	var data: Variant = (
		DataConvert.parse_json(FileAccess.get_file_as_string(path))
		if FileAccess.file_exists(path)
		else null
	)
	if data is Dictionary:
		result.apply(data as Dictionary)
	return result


func apply(data: Dictionary) -> void:
	language = "ru" if str(data.get("language", "")) == "ru" else "en"
	captions = DataConvert.to_bool(data.get("captions"), true)
	color_safe = DataConvert.to_bool(data.get("color_safe"))
	interface_scale = clampi(DataConvert.to_int(data.get("scale"), 1), 0, SCALES.size() - 1)
	challenge = clampi(DataConvert.to_int(data.get("challenge")), -1, 1)
	oaths = DataConvert.to_int(data.get("oaths")) & 7
	endless_record = maxi(0, DataConvert.to_int(data.get("endless_record")))


func snapshot() -> Dictionary:
	return {
		"language": language,
		"captions": captions,
		"color_safe": color_safe,
		"scale": interface_scale,
		"challenge": challenge,
		"oaths": oaths,
		"endless_record": endless_record,
	}


func save_local() -> Error:
	return CampaignFile.write_checkpoint(JSON.stringify(snapshot(), "  "), _path)
