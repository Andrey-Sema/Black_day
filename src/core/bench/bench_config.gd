class_name BenchConfig
extends RefCounted
## One benchmark scenario (docs/performance/WINDOWS_BENCH.md): the save, the window and options,
## the battle and day-change windows and the camera route. Both builds of a comparison read
## the same file, so they play the same save with the same settings, zoom and route.

const SCHEMA: int = 1
const MAX_ROUTE_KEYS: int = 64

var name: String = ""
## Absolute path of the story profile to play (a copy is made; the file itself is never written).
var save_path: String = ""
var window := Vector2i(1920, 1080)
## Index into GameOptions.GROUND_DETAILS.
var ground_detail: int = 0
var talk_intensity: int = 2
var language: String = "en"
var interface_scale: int = 1
## The battle runs at skip_speed up to this tick, then warms up and is measured at battle_speed.
## warmup_s and measure_s are game seconds at that speed: the window is counted in ticks.
var skip_to_tick: int = 0
var skip_speed: float = 3.0
var battle_speed: float = 1.0
var warmup_s: float = 5.0
var measure_s: float = 60.0
## After the measured window the battle is played out at finish_speed (not compared).
var finish_speed: float = 3.0
var finish_max_s: float = 900.0
## Seconds the night screen stays before "next day", and seconds measured after the switch.
var night_s: float = 3.0
var dawn_s: float = 15.0
var switch_max_s: float = 120.0
## Hard stop for the whole run.
var max_s: float = 2400.0
## Camera keys: x = seconds, y/z = offset from the battle's opening view (projected px),
## w = zoom. The route repeats every route_loop_s seconds.
var route: Array[Vector4] = []
var route_loop_s: float = 0.0
## Measurement extras (docs/performance/FRAME_TRACE.md): borderless full screen instead of a
## window, the camera route on the wall clock even with a journal, quitting after the battle
## window instead of playing out the day, a per-frame trace of the battle window, and
## experiment switches passed to BenchProbeSwitches.
var fullscreen: bool = false
var camera_wall_clock: bool = false
var stop_after_battle: bool = false
var trace: bool = false
var journal := preload("res://src/core/bench/bench_journal.gd").new()
var errors: PackedStringArray = []


## Parses a scenario. A relative "save" is resolved against [param base_dir].
static func parse(text: String, base_dir: String) -> BenchConfig:
	var config := BenchConfig.new()
	var parsed: Variant = DataConvert.parse_json(text)
	if not parsed is Dictionary:
		config.errors.append("scenario is not a JSON object")
		return config
	var data: Dictionary = parsed
	if DataConvert.to_int(data.get("schema")) != SCHEMA:
		config.errors.append("scenario schema must be %d" % SCHEMA)
	config.name = str(data.get("name", ""))
	if not StoryCatalog.valid_id(config.name.replace("-", "_")):
		config.errors.append("name: letters, numbers, '-' or '_'")
	var save := str(data.get("save", ""))
	if save.is_empty():
		config.errors.append("save: path of a story profile is required")
	elif save.is_absolute_path():
		config.save_path = save
	else:
		config.save_path = base_dir.path_join(save).simplify_path()
	config._read_window(data.get("window"))
	var settings: Dictionary = _section(data, "settings", config.errors)
	config.ground_detail = config._int(settings, "ground_detail", 0, 0, 2)
	config.talk_intensity = config._int(settings, "talk_intensity", 2, 0, 3)
	config.interface_scale = config._int(settings, "interface_scale", 1, 0, 3)
	config.language = str(settings.get("language", "en"))
	if config.language not in ["en", "ru"]:
		config.errors.append("settings.language: en or ru")
	var battle: Dictionary = _section(data, "battle", config.errors)
	config.skip_to_tick = config._int(battle, "skip_to_tick", 0, 0, 100000)
	config.skip_speed = config._float(battle, "skip_speed", 3.0, 1.0, 3.0)
	config.battle_speed = config._float(battle, "speed", 1.0, 1.0, 3.0)
	config.warmup_s = config._float(battle, "warmup_s", 5.0, 0.0, 120.0)
	config.measure_s = config._float(battle, "measure_s", 60.0, 1.0, 1800.0)
	var finish: Dictionary = _section(data, "finish", config.errors)
	config.finish_speed = config._float(finish, "speed", 3.0, 1.0, 3.0)
	config.finish_max_s = config._float(finish, "max_s", 900.0, 10.0, 7200.0)
	var change: Dictionary = _section(data, "day_change", config.errors)
	config.night_s = config._float(change, "night_s", 3.0, 0.5, 60.0)
	config.dawn_s = config._float(change, "dawn_s", 15.0, 1.0, 300.0)
	config.switch_max_s = config._float(change, "switch_max_s", 120.0, 5.0, 600.0)
	config.max_s = config._float(data, "max_s", 2400.0, 60.0, 14400.0)
	var problem := config.journal.read(data, config.skip_to_tick)
	if not problem.is_empty():
		config.errors.append(problem)
	config._read_route(_section(data, "camera", config.errors))
	var extras: Dictionary = _section(data, "measure", config.errors)
	config.fullscreen = DataConvert.to_bool(extras.get("fullscreen", false))
	config.camera_wall_clock = str(extras.get("camera_clock", "tick")) == "wall"
	config.stop_after_battle = DataConvert.to_bool(extras.get("stop_after_battle", false))
	config.trace = DataConvert.to_bool(extras.get("trace", false))
	return config


static func _section(data: Dictionary, key: String, problems: PackedStringArray) -> Dictionary:
	var value: Variant = data.get(key, {})
	if value is Dictionary:
		return value
	problems.append("%s must be an object" % key)
	return {}


func is_valid() -> bool:
	return errors.is_empty()


## Ticks of the warm-up and of the measured battle window (seconds at battle_speed).
func warmup_ticks() -> int:
	return roundi(warmup_s * SimWorld.TICK_RATE * battle_speed)


func measure_ticks() -> int:
	return roundi(measure_s * SimWorld.TICK_RATE * battle_speed)


## Offset (x, y) from the opening view and zoom (z) at [param seconds] into a measured window.
func camera_at(seconds: float) -> Vector3:
	if route.is_empty():
		return Vector3(0.0, 0.0, 1.0)
	var t := fposmod(seconds, route_loop_s) if route_loop_s > 0.0 else seconds
	var previous := route[0]
	if t <= previous.x:
		return Vector3(previous.y, previous.z, previous.w)
	for key in route:
		if t <= key.x:
			var share := (t - previous.x) / maxf(key.x - previous.x, 0.000001)
			var a := Vector3(previous.y, previous.z, previous.w)
			return a.lerp(Vector3(key.y, key.z, key.w), share)
		previous = key
	return Vector3(previous.y, previous.z, previous.w)


func _read_window(value: Variant) -> void:
	if value == null:
		return
	if not value is Array or (value as Array).size() != 2:
		errors.append("window: [width, height]")
		return
	var size: Array = value
	window = Vector2i(DataConvert.to_int(size[0]), DataConvert.to_int(size[1]))
	if window.x < 640 or window.y < 360 or window.x > 7680 or window.y > 4320:
		errors.append("window: from 640x360 to 7680x4320")


func _read_route(camera: Dictionary) -> void:
	var keys: Variant = camera.get("keys", [])
	if not keys is Array or (keys as Array).is_empty():
		errors.append("camera.keys: at least one [seconds, dx, dy, zoom]")
		return
	if (keys as Array).size() > MAX_ROUTE_KEYS:
		errors.append("camera.keys: at most %d keys" % MAX_ROUTE_KEYS)
		return
	var last := -1.0
	for item: Variant in keys:
		if not item is Array or (item as Array).size() != 4:
			errors.append("camera.keys: each key is [seconds, dx, dy, zoom]")
			return
		var row: Array = item
		var key := Vector4(
			DataConvert.to_float(row[0]),
			DataConvert.to_float(row[1]),
			DataConvert.to_float(row[2]),
			DataConvert.to_float(row[3])
		)
		if key.x <= last and not route.is_empty():
			errors.append("camera.keys: seconds must increase")
			return
		if key.w < BattleCamera.MIN_ZOOM or key.w > BattleCamera.MAX_ZOOM:
			errors.append(
				(
					"camera.keys: zoom from %.1f to %.1f"
					% [BattleCamera.MIN_ZOOM, BattleCamera.MAX_ZOOM]
				)
			)
			return
		last = key.x
		route.append(key)
	route_loop_s = _float(camera, "loop_s", 0.0, 0.0, 3600.0)
	if route_loop_s > 0.0 and route_loop_s < route[route.size() - 1].x:
		errors.append("camera.loop_s: not shorter than the last key")


func _int(section: Dictionary, key: String, fallback: int, low: int, high: int) -> int:
	var value := DataConvert.to_int(section.get(key, fallback), fallback)
	if value < low or value > high:
		errors.append("%s: from %d to %d" % [key, low, high])
	return clampi(value, low, high)


func _float(section: Dictionary, key: String, fallback: float, low: float, high: float) -> float:
	var value := DataConvert.to_float(section.get(key, fallback), fallback)
	if value < low or value > high:
		errors.append("%s: from %s to %s" % [key, low, high])
	return clampf(value, low, high)
