class_name SiegeDisplayStage
extends Node2D
## Test scene for the siege display adapter (scenes/dev/siege_display_stage.tscn), apart from
## the battle scene: a siege owner runs on a worker thread through SiegeDisplayPump; every
## drawn frame takes one SiegeDisplayUpdate, draws the soldiers of its snapshot and turns its
## events into effects and sounds, with the sound banks of the real battle (BattleSounds).
##
## Effects and sounds are logged by event serial, so a test can prove that frames skipped by
## the drawing lose nothing and repeat nothing, and that a new battle plays nothing of the old.
## A frame plays at most VOICES_PER_FRAME sounds; the rest wait for the next frames in order
## (BattleFeedback drops them instead: that is the battle scene's choice, not changed here).

const VOICES: int = 10
const VOICES_PER_FRAME: int = 6
const EFFECT_SECONDS: float = 0.5

## Ticks the owner runs per drawn frame when the scene runs by itself.
var ticks_per_frame: int = 1
## Serials that made an effect / a sound, in the order they did (one entry per event).
var effect_log := PackedInt64Array()
var sound_log := PackedInt64Array()
var sound_names: Array[String] = []
## Every event serial the view received, for the test's bookkeeping.
var received := PackedInt64Array()
## Real voices play only with a sound device (as BattleFeedback); the logs are kept either way.
var audible: bool = (
	DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
)

var display := SiegeDisplay.new()
var pump: SiegeDisplayPump
var _generation: int = 0
var _frame: SiegeDisplayFrame
var _effects: Array[Dictionary] = []
var _sounds: Array[Array] = []
var _voices: Array[AudioStreamPlayer2D] = []
var _voice: int = 0


func _init() -> void:
	for i in VOICES:
		var voice := AudioStreamPlayer2D.new()
		voice.bus = &"Master"
		_voices.append(voice)
		add_child(voice)


func _ready() -> void:
	if pump == null:
		var source := SiegeTestSource.new(1)
		source.notices = {
			40: PackedInt64Array([SiegeEventStream.BREACH, 2]),
			90: PackedInt64Array([SiegeEventStream.TOWER_FELL, 3, SiegeEventStream.CAPTURE, 2])
		}
		start_battle(source, 1)


func _exit_tree() -> void:
	if pump != null:
		pump.wait()
	# A voice freed while it plays leaves its playback in the audio server (as BattleFeedback).
	for voice in _voices:
		voice.stop()
		voice.stream = null


## Shows a new battle: everything of the previous one (snapshot, queued events, effects,
## sounds waiting for a voice) is dropped before its first frame.
func start_battle(source: Object, generation: int, threaded: bool = true) -> bool:
	if pump != null:
		pump.wait()
	if not display.begin(generation):
		return false
	_generation = generation
	_frame = null
	_effects.clear()
	_sounds.clear()
	for voice in _voices:
		voice.stop()
	pump = SiegeDisplayPump.new(source, display, generation, threaded)
	pump.publish_now()
	return true


func _process(delta: float) -> void:
	show_frame(delta)
	pump.start(ticks_per_frame)


## One drawn frame: take what the owner finished, start effects and sounds, redraw.
func show_frame(delta: float = 0.0) -> void:
	var update := display.take()
	if update.frame != null:
		_frame = update.frame
	for item in update.events:
		if item.generation != _generation:
			continue  # SiegeDisplay already refuses these; the view keeps its own guard.
		received.append(item.serial)
		var effect := effect_of(item)
		if effect != &"":
			effect_log.append(item.serial)
			_effects.append({"kind": effect, "at": _point(item), "time": EFFECT_SECONDS})
		var sound := sound_of(item)
		if sound != "":
			_sounds.append([item.serial, sound, _point(item)])
	_play_sounds()
	for effect in _effects:
		effect.time = (effect.time as float) - delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return (e.time as float) > 0.0)
	queue_redraw()


## Sounds waiting for a voice (more events arrived than a frame plays).
func sounds_waiting() -> int:
	return _sounds.size()


func shown_tick() -> int:
	return -1 if _frame == null else _frame.tick


## The battle sound of an event, as BattleFeedback.events() picks it ("" for none).
static func sound_of(item: SiegeDisplayEvent) -> String:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		match item.notice:
			SiegeEventStream.BREACH:
				return "impact"
			SiegeEventStream.TOWER_FELL:
				return "splinter"
		return ""
	var e := item.event
	match e.type:
		SimEvent.Type.FIRE:
			if e.projectile_kind == UnitDef.Projectile.BULLET:
				return "musket"
			return "" if e.projectile_kind == UnitDef.Projectile.NONE else "bow"
		SimEvent.Type.HIT, SimEvent.Type.BRACED, SimEvent.Type.CHARGE:
			return BattleSounds.sound_of_blow(e)
		SimEvent.Type.DIED:
			return "death"
		SimEvent.Type.IMPACT:
			return "impact"
	return ""


## The effect drawn for an event (&"" for none).
static func effect_of(item: SiegeDisplayEvent) -> StringName:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		return (
			[&"breach", &"capture", &"retake", &"tower_fell"][item.notice]
			if item.notice < 4
			else &""
		)
	match item.event.type:
		SimEvent.Type.FIRE:
			return &"" if item.event.projectile_kind == UnitDef.Projectile.NONE else &"muzzle"
		SimEvent.Type.HIT, SimEvent.Type.BRACED, SimEvent.Type.CHARGE:
			return &"spark"
		SimEvent.Type.DIED:
			return &"death"
		SimEvent.Type.IMPACT:
			return &"impact"
	return &""


func _point(item: SiegeDisplayEvent) -> Vector2:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		return Vector2(600 + 80 * item.section, 120)
	var e := item.event
	if e.type == SimEvent.Type.FIRE:
		return BattleSpace.project(e.from, e.source_z)
	return BattleSpace.project(e.to, e.target_z)


func _play_sounds() -> void:
	var count := mini(VOICES_PER_FRAME, _sounds.size())
	for i in count:
		var entry: Array = _sounds[i]
		var sound: String = entry[1]
		sound_log.append(entry[0] as int)
		sound_names.append(sound)
		if not audible:
			continue
		var takes := BattleSounds.bank(sound)
		var voice := _voices[_voice % VOICES]
		voice.stop()
		voice.stream = takes[_voice % takes.size()]
		voice.position = entry[2]
		voice.volume_db = BattleSounds.LOUDNESS[sound]
		voice.play()
		_voice = (_voice + 1) % 60
	_sounds = _sounds.slice(count)


func _draw() -> void:
	if _frame == null:
		return
	var font := ThemeDB.fallback_font
	# Wall sections from the snapshot (the breach itself comes only as the owner's notice).
	var walls := _frame.layout.section_hp
	for i in walls.size():
		var standing := walls[i] > 0
		var color := Color(0.6, 0.58, 0.5) if standing else Color(0.35, 0.2, 0.15)
		draw_rect(Rect2(Vector2(560 + 80 * i, 100), Vector2(70, 40)), color)
	var actors := _frame.layout.actors()
	var positions: PackedVector2Array = actors.positions
	var teams: PackedInt32Array = actors.teams
	for i in positions.size():
		var color := Color(0.85, 0.3, 0.25) if teams[i] == 1 else Color(0.3, 0.5, 0.9)
		draw_circle(BattleSpace.project(positions[i]), 10.0, color)
	for effect in _effects:
		var share := (effect.time as float) / EFFECT_SECONDS
		var big: bool = effect.kind in [&"breach", &"tower_fell", &"impact"]
		var tint := Color(1, 0.45, 0.2, share) if big else Color(1, 0.85, 0.35, share)
		draw_circle(effect.at as Vector2, (34.0 if big else 9.0) * share, tint)
	var stats := display.stats()
	var lines: Array[String] = [
		"battle %d   tick %d   snapshot #%d" % [_generation, _frame.tick, _frame.serial],
		(
			"events %d   effects %d   sounds %d (waiting %d)"
			% [received.size(), effect_log.size(), sound_log.size(), _sounds.size()]
		),
		(
			"lost %d   repeated %d   stale %d"
			% [stats[&"lost_events"], stats[&"repeated_events"], stats[&"stale"]]
		),
	]
	for i in lines.size():
		draw_string(font, Vector2(24, 40 + 26 * i), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
