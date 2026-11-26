class_name GameOptions
extends RefCounted

const PATH: String = "user://game-options.json"
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.30]
## Frame limit choices: 0 follows the monitor (V-Sync), -1 is unlimited. Without a limit a
## light 2D scene renders hundreds of frames a second and keeps the CPU and GPU busy for
## nothing, so the default follows the monitor.
const FRAME_LIMITS: Array[int] = [0, 60, 120, 144, 240, -1]

var language: String = "en"
var captions: bool = true
var color_safe: bool = false
var interface_scale: int = 1
var challenge: int = 0
var oaths: int = 0
var frame_limit: int = 0
var tutorial_done: bool = false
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
	tutorial_done = DataConvert.to_bool(data.get("tutorial_done"))
	frame_limit = clampi(DataConvert.to_int(data.get("frame_limit")), 0, FRAME_LIMITS.size() - 1)


func snapshot() -> Dictionary:
	return {
		"language": language,
		"captions": captions,
		"color_safe": color_safe,
		"scale": interface_scale,
		"challenge": challenge,
		"oaths": oaths,
		"frame_limit": frame_limit,
		"tutorial_done": tutorial_done,
	}


func save_local() -> Error:
	return CampaignFile.write_checkpoint(JSON.stringify(snapshot(), "  "), _path)


## Applies [member frame_limit]: V-Sync for the monitor's rate, or a fixed frame cap (the cap
## also holds when a graphics driver forces V-Sync off).
func apply_frame_limit() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return
	var limit := FRAME_LIMITS[frame_limit]
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if limit == 0 else DisplayServer.VSYNC_DISABLED
	)
	Engine.max_fps = maxi(0, limit)
