class_name GameOptions
extends RefCounted

enum WindowMode { WINDOWED, FULLSCREEN, BORDERLESS }

const PATH: String = "user://game-options.json"
## The tutorial grew a morning part (0.18.0): a new key shows it again to those who finished
## the old one.
const TUTORIAL_KEY: String = "tutorial_morning_done"
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.30]
## Frame limit choices: 0 follows the monitor (V-Sync), -1 is unlimited. Without a limit a
## light 2D scene renders hundreds of frames a second and keeps the CPU and GPU busy for
## nothing, so the default follows the monitor.
const FRAME_LIMITS: Array[int] = [0, 60, 120, 144, 240, -1]
## Frames a second while the game's window is not the active one (frame_ceiling).
const BACKGROUND_FPS: int = 30
## Android keeps the native display policy: these are optional engine-side ceilings.
const ANDROID_FRAME_LIMITS: Array[int] = [0, 30, 60, 90]
## Share of the screen's resolution the siege ground shader paints at
## (StonewatchGround.set_detail_scale). The full-screen ground is the costliest pass on a
## phone or an integrated GPU; at 75% the picture is hard to tell apart
## (docs/performance/ANDROID_GROUND.md).
const GROUND_DETAILS: Array[float] = [1.0, 0.75, 0.5]
## Audio buses (default_bus_layout.tres): every player sends to one of them.
const MUSIC_BUS: StringName = &"Music"
const EFFECTS_BUS: StringName = &"Effects"
const VOICE_BUS: StringName = &"Voice"
## The volume sliders (0..100 %), in this order: the whole game, then each bus.
const VOLUME_BUSES: Array[StringName] = [&"Master", MUSIC_BUS, EFFECTS_BUS, VOICE_BUS]

## Until the player picks one, the language of the system (Russian, Ukrainian, Belarusian
## or Kazakh systems get Russian, the rest English).
var language: String = system_language(OS.get_locale())
var captions: bool = true
var color_safe: bool = false
## Frames per second in the corner (0.18.0).
var show_fps: bool = false
## Health bars over the fortress, the engines and the soldiers in battle. The preparations
## always show the fortress's.
var battle_bars: bool = true
var interface_scale: int = 1
var challenge: int = 0
var enemy_tactics: int = 0
## The title continues the profile the player last opened, not always the default one.
var story_profile: String = "default"
var oaths: int = 0
var frame_limit: int = 0
var android_frame_limit: int = 0
## Index into [constant GROUND_DETAILS]; 75% unless the player picks another.
var android_ground_detail: int = 1
## The same on a computer: full unless the player lowers it (a weak integrated GPU).
var desktop_ground_detail: int = 0
## Decorative local structure debris: 0 off, 1 normal, 2 high. This never changes rules.
var structure_debris_level: int = 1
var tutorial_done: bool = false
## Battle chatter (0.15.0). Visual only: how many speech bubbles to show (0 none, 1 the
## important ones, 2 normal, 3 all) and whether soldiers may wink at the player. The
## scenario rule [member awareness] (self-aware soldiers change morale) goes into the battle's
## replay, so a battle replays the same whatever the options are later.
var talk_intensity: int = 2
var talk_meta: bool = true
## Speech bubbles mumbled aloud (Babble).
var talk_voices: bool = true
## Optional censored profanity in visible chatter; never enabled by default.
var profane_dialogue: bool = false
var awareness: bool = true
## Volume per bus of [constant VOLUME_BUSES], in percent.
var volumes: Array[int] = [80, 70, 90, 90]
## Borderless full screen by default: in a window the cursor slips off the edge and the
## camera stops scrolling (a player's report, 0.18.0).
var window_mode: WindowMode = WindowMode.BORDERLESS
## The cursor stays inside the game window (edge scrolling works in a window too).
var confine_cursor: bool = true
## Hints at first sight (FirstSight, 0.18.0): shown at all, and the ones already seen.
var battle_hints: bool = true
## Campaign battles on the C++ core where it admits them (the launch flags do the same).
## Refused battles stay on GDScript; an explicit off setting is preserved.
var native_battles: bool = true
var seen_hints: PackedStringArray = []
## The music player: the game's score or the player's own lists.
var music := MusicChoice.new()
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
	confine_cursor = DataConvert.to_bool(data.get("confine_cursor"), true)
	color_safe = DataConvert.to_bool(data.get("color_safe"))
	show_fps = DataConvert.to_bool(data.get("show_fps"))
	battle_bars = DataConvert.to_bool(data.get("battle_bars"), true)
	interface_scale = clampi(DataConvert.to_int(data.get("scale"), 1), 0, SCALES.size() - 1)
	challenge = clampi(DataConvert.to_int(data.get("challenge")), -1, 1)
	enemy_tactics = clampi(DataConvert.to_int(data.get("enemy_tactics")), 0, 2)
	var profile := str(data.get("story_profile", ""))
	story_profile = profile if StoryCatalog.valid_id(profile) else "default"
	oaths = DataConvert.to_int(data.get("oaths")) & 7
	tutorial_done = DataConvert.to_bool(data.get(TUTORIAL_KEY))
	frame_limit = clampi(DataConvert.to_int(data.get("frame_limit")), 0, FRAME_LIMITS.size() - 1)
	android_frame_limit = clampi(
		DataConvert.to_int(data.get("android_frame_limit")), 0, ANDROID_FRAME_LIMITS.size() - 1
	)
	android_ground_detail = clampi(
		DataConvert.to_int(data.get("android_ground_detail"), 1), 0, GROUND_DETAILS.size() - 1
	)
	desktop_ground_detail = clampi(
		DataConvert.to_int(data.get("desktop_ground_detail")), 0, GROUND_DETAILS.size() - 1
	)
	structure_debris_level = clampi(DataConvert.to_int(data.get("structure_debris_level"), 1), 0, 2)
	talk_intensity = clampi(DataConvert.to_int(data.get("talk_intensity"), 2), 0, 3)
	talk_meta = DataConvert.to_bool(data.get("talk_meta"), true)
	talk_voices = DataConvert.to_bool(data.get("talk_voices"), true)
	profane_dialogue = DataConvert.to_bool(data.get("profane_dialogue"))
	awareness = DataConvert.to_bool(data.get("awareness"), true)
	var saved: Variant = data.get("volumes")
	if saved is Array:
		var list: Array = saved
		for i in mini(list.size(), volumes.size()):
			volumes[i] = clampi(DataConvert.to_int(list[i], volumes[i]), 0, 100)
	battle_hints = DataConvert.to_bool(data.get("battle_hints"), true)
	music.apply(data.get("music"))
	native_battles = DataConvert.to_bool(data.get("native_battles"), true)
	seen_hints.clear()
	var seen: Variant = data.get("seen_hints")
	if seen is Array:
		for id: Variant in seen as Array:
			if str(id) not in seen_hints and seen_hints.size() < 64:
				seen_hints.append(str(id))
	window_mode = (
		clampi(
			DataConvert.to_int(data.get("window_mode"), WindowMode.BORDERLESS),
			0,
			WindowMode.BORDERLESS
		)
		as WindowMode
	)


func snapshot() -> Dictionary:
	return {
		"language": language,
		"captions": captions,
		"confine_cursor": confine_cursor,
		"color_safe": color_safe,
		"show_fps": show_fps,
		"battle_bars": battle_bars,
		"scale": interface_scale,
		"challenge": challenge,
		"enemy_tactics": enemy_tactics,
		"story_profile": story_profile,
		"oaths": oaths,
		"frame_limit": frame_limit,
		"android_frame_limit": android_frame_limit,
		"android_ground_detail": android_ground_detail,
		"desktop_ground_detail": desktop_ground_detail,
		"structure_debris_level": structure_debris_level,
		TUTORIAL_KEY: tutorial_done,
		"talk_intensity": talk_intensity,
		"talk_meta": talk_meta,
		"talk_voices": talk_voices,
		"profane_dialogue": profane_dialogue,
		"awareness": awareness,
		"volumes": volumes.duplicate(),
		"window_mode": int(window_mode),
		"battle_hints": battle_hints,
		"native_battles": native_battles,
		"seen_hints": Array(seen_hints),
		"music": music.snapshot(),
	}


func save_local() -> Error:
	return CampaignFile.write_checkpoint(JSON.stringify(snapshot(), "  "), _path)


## Applies [member frame_limit]: V-Sync for the monitor's rate, or a fixed frame cap (the cap
## also holds when a graphics driver forces V-Sync off).
func apply_frame_limit() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if OS.has_feature("android"):
		Engine.max_fps = ANDROID_FRAME_LIMITS[android_frame_limit]
		return  # Leave Android's native presentation policy and refresh rate alone.
	if OS.has_feature("mobile"):
		return
	DisplayServer.window_set_vsync_mode(
		(
			DisplayServer.VSYNC_ENABLED
			if FRAME_LIMITS[frame_limit] == 0
			else DisplayServer.VSYNC_DISABLED
		)
	)
	Engine.max_fps = frame_ceiling(false)


## The engine's frame cap on a computer (0: none). Behind another window or minimised the
## battle goes on, but nobody watches it closely: V-Sync does not hold a minimised window
## back, so without this cap the loop would spin as fast as the processor allows.
func frame_ceiling(in_background: bool) -> int:
	var limit := maxi(0, FRAME_LIMITS[frame_limit])
	if not in_background:
		return limit
	return BACKGROUND_FPS if limit == 0 else mini(limit, BACKGROUND_FPS)


func watch_focus(focused: bool) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return
	Engine.max_fps = frame_ceiling(not focused)


## The ground shader's share of the screen's resolution ([constant GROUND_DETAILS]): the
## Android choice on a phone, the desktop one elsewhere.
func ground_detail() -> float:
	return ground_detail_for(OS.has_feature("android"))


func ground_detail_for(android: bool) -> float:
	return GROUND_DETAILS[android_ground_detail if android else desktop_ground_detail]


## Decibels for a slider at [param percent]: silent at 0, the bus's full level at 100.
static func volume_db(percent: int) -> float:
	return -80.0 if percent <= 0 else linear_to_db(float(percent) / 100.0)


## Sets the bus volumes from [member volumes] (a missing bus is skipped).
func apply_audio() -> void:
	for i in VOLUME_BUSES.size():
		var bus := AudioServer.get_bus_index(VOLUME_BUSES[i])
		if bus < 0:
			continue
		AudioServer.set_bus_volume_db(bus, volume_db(volumes[i]))
		AudioServer.set_bus_mute(bus, volumes[i] <= 0)


## Applies [member window_mode] (desktop only: phones are always full screen).
func apply_window() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		return
	var mode := DisplayServer.WINDOW_MODE_WINDOWED
	if window_mode == WindowMode.FULLSCREEN:
		mode = DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	elif window_mode == WindowMode.BORDERLESS:
		mode = DisplayServer.WINDOW_MODE_FULLSCREEN
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED if confine_cursor else Input.MOUSE_MODE_VISIBLE
	var current := DisplayServer.window_get_mode()
	if (
		mode == DisplayServer.WINDOW_MODE_WINDOWED
		and current == DisplayServer.WINDOW_MODE_MAXIMIZED
	):
		return  # a maximised window is still a window: leave it as the player made it
	if current != mode:
		DisplayServer.window_set_mode(mode)
