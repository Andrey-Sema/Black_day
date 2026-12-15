class_name SiegeDisplayStage
extends Node2D
## Test scene for the siege display (scenes/dev/siege_display_stage.tscn), apart from the
## battle scene. The scene's own frame loop is the only thing that steps the owner (no thread
## of its own): advance() runs a job of ticks and delivers the owner's presentation once
## (SiegeDisplayFeed); show_frame() takes one SiegeDisplayUpdate, draws its state and turns
## its messages into effects, battle sounds (BattleSounds) and lines of speech.
##
## Effects, sounds and lines are logged by message serial, so a test can prove that frames
## the drawing skipped lose nothing and repeat nothing, and that a new battle plays nothing of
## the old. A frame plays at most VOICES_PER_FRAME sounds; the rest wait for the next frames
## in order (BattleFeedback drops them instead: the battle scene's choice, not changed here).

const VOICES: int = 10
const VOICES_PER_FRAME: int = 6
const EFFECT_SECONDS: float = 0.5
const ACTOR: int = 23
const SECTION: int = 5

## Ticks the owner runs per drawn frame when the scene runs by itself.
var ticks_per_frame: int = 1
## Called after every owner step with the new tick (tests step a reference battle with it).
var on_tick: Callable = Callable()
## Serials that made an effect / a sound / a line, in the order they did (once per message).
var effect_log := PackedInt64Array()
var sound_log := PackedInt64Array()
var sound_names: Array[String] = []
var line_log := PackedInt64Array()
var lines: PackedStringArray = []
## Every message the view received, in the order it did.
var history: Array[SiegeDisplayEvent] = []
## Real voices play only with a sound device (as BattleFeedback); the logs are kept either way.
var audible: bool = (
	DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
)

var display := SiegeDisplay.new()
var feed: SiegeDisplayFeed
var owner_steps: Object
var refused_steps: int = 0
var _generation: int = 0
var _frame: SiegeDisplayFrame
var _effects: Array[Dictionary] = []
var _sounds: Array[Array] = []
var _subtitle: String = ""
var _voices: Array[AudioStreamPlayer2D] = []
var _voice: int = 0
var _commands := PackedInt64Array()


func _init() -> void:
	for i in VOICES:
		var voice := AudioStreamPlayer2D.new()
		_voices.append(voice)
		add_child(voice)


func _ready() -> void:
	if feed == null:
		var source := SiegeTestSource.new(1)
		source.notices = {
			40: PackedInt64Array([SiegeDisplayEvent.BREACH, 2]),
			90: PackedInt64Array([SiegeDisplayEvent.TOWER_FELL, 3, SiegeDisplayEvent.CAPTURE, 2])
		}
		display.begin(1)
		start_battle(source, SiegeDisplayFeed.new(source, display, 1))


func _exit_tree() -> void:
	# A voice freed while it plays leaves its playback in the audio server (as BattleFeedback).
	for voice in _voices:
		voice.stop()
		voice.stream = null


## Shows a new battle: [param stepper] (the owner) steps it, [param p_feed] reads it into
## [member display] (whose generation it already began). Everything of the previous battle
## (state, queued messages, effects, sounds waiting for a voice) is dropped before its first
## frame.
func start_battle(stepper: Object, p_feed: SiegeDisplayFeed) -> bool:
	if p_feed == null or p_feed.display != display:
		return false
	if display.current_generation() != p_feed.generation:
		return false
	owner_steps = stepper
	feed = p_feed
	_generation = p_feed.generation
	_frame = null
	_effects.clear()
	_sounds.clear()
	_subtitle = ""
	for voice in _voices:
		voice.stop()
	feed.deliver()
	return true


func _process(delta: float) -> void:
	var probe_at := Time.get_ticks_usec()
	_probe_process(delta)
	DrawProbe.add(DrawProbe.Slot.SIEGE_STAGE, probe_at)


func _probe_process(delta: float) -> void:
	show_frame(delta)
	advance(ticks_per_frame)


## Commands (the owner's packet) for the next step.
func queue_commands(packet: PackedInt64Array) -> void:
	_commands.append_array(packet)


## One job: [param ticks] owner steps, then one delivery. False if the owner refused a step.
func advance(ticks: int) -> bool:
	var ok := true
	for i in ticks:
		var commands := _commands
		_commands = PackedInt64Array()
		if not owner_steps.call(&"step", commands):
			refused_steps += 1
			ok = false
			break
		if on_tick.is_valid():
			on_tick.call()
	feed.deliver()
	return ok


## One drawn frame: take what the owner finished, start effects, sounds and lines, redraw.
func show_frame(delta: float = 0.0) -> void:
	var update := display.take()
	if update.frame != null:
		_frame = update.frame
	for item in update.events:
		if item.generation != _generation:
			continue  # SiegeDisplay already refuses these; the view keeps its own guard.
		history.append(item)
		var effect := effect_of(item)
		if effect != &"":
			effect_log.append(item.serial)
			_effects.append({"kind": effect, "at": _point(item), "time": EFFECT_SECONDS})
		var sound := sound_of(item)
		if sound != "":
			_sounds.append([item.serial, sound, _point(item)])
		if item.kind == SiegeDisplayEvent.Kind.COMBAT and item.event.type == SimEvent.Type.TALK:
			line_log.append(item.serial)
			lines.append(item.event.line)
			_subtitle = item.event.line
	_play_sounds()
	for effect in _effects:
		effect.time = (effect.time as float) - delta
	_effects = _effects.filter(func(e: Dictionary) -> bool: return (e.time as float) > 0.0)
	queue_redraw()


## Sounds waiting for a voice (more messages arrived than a frame plays).
func sounds_waiting() -> int:
	return _sounds.size()


func shown_tick() -> int:
	return -1 if _frame == null else _frame.tick


func shown() -> SiegeDisplayFrame:
	return _frame


## The battle sound of a message, as BattleFeedback.events() picks it ("" for none).
static func sound_of(item: SiegeDisplayEvent) -> String:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		match item.notice:
			SiegeDisplayEvent.BREACH:
				return "impact"
			SiegeDisplayEvent.TOWER_FELL:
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


## The effect drawn for a message (&"" for none).
static func effect_of(item: SiegeDisplayEvent) -> StringName:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		const NAMES: Array[StringName] = [&"breach", &"capture", &"retake", &"tower_fell"]
		return NAMES[item.notice] if item.notice >= 0 and item.notice < NAMES.size() else &""
	match item.event.type:
		SimEvent.Type.FIRE:
			return &"" if item.event.projectile_kind == UnitDef.Projectile.NONE else &"muzzle"
		SimEvent.Type.HIT, SimEvent.Type.BRACED, SimEvent.Type.CHARGE:
			return &"spark"
		SimEvent.Type.DIED:
			return &"death"
		SimEvent.Type.IMPACT:
			return &"impact"
		SimEvent.Type.TALK:
			return &"talk"
	return &""


func _point(item: SiegeDisplayEvent) -> Vector2:
	if item.kind == SiegeDisplayEvent.Kind.NOTICE:
		return Vector2(600 + 80 * item.section, 120)
	var e := item.event
	if e.type in [SimEvent.Type.FIRE, SimEvent.Type.TALK]:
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
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.SIEGE_STAGE, probe_at)


func _probe_draw() -> void:
	if _frame == null:
		return
	var state := _frame.presentation
	var font := ThemeDB.fallback_font
	var walls: PackedFloat64Array = state.get("sections", PackedFloat64Array())
	for i in walls.size() / SECTION:
		var standing := walls[i * SECTION + 1] > 0
		var color := Color(0.6, 0.58, 0.5) if standing else Color(0.35, 0.2, 0.15)
		draw_rect(Rect2(Vector2(560 + 80 * i, 100), Vector2(70, 40)), color)
	var actors: PackedFloat64Array = state.get("actors", PackedFloat64Array())
	for at in range(0, actors.size(), ACTOR):
		var color := Color(0.85, 0.3, 0.25) if actors[at + 3] == 1 else Color(0.3, 0.5, 0.9)
		var point := Vector2(actors[at + 6], actors[at + 7])
		draw_circle(BattleSpace.project(point, actors[at + 8]), 4.0, color)
	for effect in _effects:
		var share := (effect.time as float) / EFFECT_SECONDS
		var big: bool = effect.kind in [&"breach", &"tower_fell", &"impact"]
		var tint := Color(1, 0.45, 0.2, share) if big else Color(1, 0.85, 0.35, share)
		if effect.kind == &"talk":
			tint = Color(1, 1, 1, share)
		draw_circle(effect.at as Vector2, (34.0 if big else 6.0) * share, tint)
	var stats := display.stats()
	var text: Array[String] = [
		"battle %d   tick %d   state #%d" % [_generation, _frame.tick, _frame.serial],
		(
			"messages %d   effects %d   sounds %d (waiting %d)   lines %d"
			% [history.size(), effect_log.size(), sound_log.size(), _sounds.size(), lines.size()]
		),
		(
			"acknowledged %d   repeated %d   stale %d   backpressure %d"
			% [
				feed.acknowledged,
				stats[&"repeated_events"],
				stats[&"stale"],
				stats[&"backpressure"]
			]
		),
		_subtitle,
	]
	for i in text.size():
		draw_string(font, Vector2(24, 40 + 26 * i), text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 20)
