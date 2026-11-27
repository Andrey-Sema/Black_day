class_name GameOptions
extends RefCounted

const PATH: String = "user://game-options.json"
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.30]
## Frame limit choices: 0 follows the monitor (V-Sync), -1 is unlimited. Without a limit a
## light 2D scene renders hundreds of frames a second and keeps the CPU and GPU busy for
## nothing, so the default follows the monitor.
const FRAME_LIMITS: Array[int] = [0, 60, 120, 144, 240, -1]

## Until the player picks one, the language of the system (Russian, Ukrainian, Belarusian
## or Kazakh systems get Russian, the rest English).
var language: String = system_language(OS.get_locale())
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


## The game language for the system locale [param locale] ("ru_RU", "uk", "en_US"...).
static func system_language(locale: String) -> String:
	var code := locale.to_lower().get_slice("_", 0).get_slice("-", 0)
	return "ru" if code in ["ru", "uk", "be", "kk"] else "en"


func apply(data: Dictionary) -> void:
	var chosen := str(data.get("language", ""))
	language = chosen if chosen in ["ru", "en"] else system_language(OS.get_locale())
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
