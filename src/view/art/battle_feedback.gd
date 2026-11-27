class_name BattleFeedback
extends Node2D

const SHOT := preload("res://assets/audio/shot.wav")
const HIT := preload("res://assets/audio/hit.wav")
const CRY := preload("res://assets/audio/cry.wav")
const ALARM := preload("res://assets/audio/alarm.wav")
const IMPACT := preload("res://assets/audio/impact.wav")
const QUIET := preload("res://assets/audio/quiet.wav")
const COMBAT := preload("res://assets/audio/combat.wav")
const VOICES: int = 10

var subtitle: String = ""
var _subtitle_until: float = 0.0
var _audible: bool = true

var _voices: Array[AudioStreamPlayer2D] = []
var _music := AudioStreamPlayer.new()
var _voice: int = 0
var _shake: float = 0.0
var _time: float = 0.0
var _alarm_machine: int = -1
var _world: SimWorld
var _selection: Selection
var _alpha: float
var _effects: Array[Effect] = []
var _flyers := FlyerArt.new()
var _air := Node2D.new()
var _atmosphere := BattleAtmosphere.new()


class Effect:
	extends RefCounted
	var type: SimEvent.Type
	var point: Vector2
	var time: float
	var lifetime: float
	var direction: float

	func _init(kind: SimEvent.Type, at: Vector2, duration: float, facing: float = 1.0) -> void:
		type = kind
		point = at
		time = duration
		lifetime = duration
		direction = facing


func _ready() -> void:
	z_index = 4
	_air.z_as_relative = false
	_air.z_index = 1
	_air.draw.connect(_paint_flyers)
	add_child(_air)
	add_child(_atmosphere)
	add_child(_music)
	_audible = DisplayServer.get_name() != "headless"
	if not _audible:
		return
	_music.volume_db = -23.0
	_music.finished.connect(_music.play)
	for i in VOICES:
		var sound := AudioStreamPlayer2D.new()
		sound.max_distance = 950.0
		sound.attenuation = 1.35
		add_child(sound)
		_voices.append(sound)


func reset() -> void:
	_effects.clear()
	_alarm_machine = -1
	_shake = 0.0


func events(messages: Array[SimEvent], camera_position: Vector2) -> void:
	var played := 0
	for event in messages:
		var point := BattleSpace.project(event.to, event.target_z)
		var sound: AudioStreamWAV
		match event.type:
			SimEvent.Type.FIRE:
				if event.projectile_kind == UnitDef.Projectile.BULLET:
					point = BattleSpace.project(event.from, event.source_z)
					var direction := -1.0 if event.to.x < event.from.x else 1.0
					point += Vector2(direction * 28.0, -19.0)
					sound = SHOT
					_effects.append(
						Effect.new(event.type, point, SiegeEffects.MUZZLE_LIFETIME, direction)
					)
			SimEvent.Type.HIT, SimEvent.Type.BRACED, SimEvent.Type.CHARGE:
				sound = HIT
				_effects.append(Effect.new(event.type, point - Vector2(0, 18), 0.24))
			SimEvent.Type.DIED:
				sound = CRY
			SimEvent.Type.IMPACT:
				sound = IMPACT
				_effects.append(Effect.new(event.type, point, 0.57))
				var distance := point.distance_to(camera_position)
				_shake = maxf(_shake, 6.5 * (1.0 - clampf(distance / 700.0, 0.0, 1.0)))
		if sound != null and played < 6 and point.distance_squared_to(camera_position) < 950.0 ** 2:
			_play(sound, point)
			if sound == SHOT or sound == IMPACT or sound == CRY:
				_caption(sound)
			played += 1
	while _effects.size() > 220:
		_effects.pop_front()


func update(
	world: SimWorld, selection: Selection, ticker: FixedTicker, camera: BattleCamera, delta: float
) -> void:
	_world = world
	_selection = selection
	_alpha = ticker.get_alpha()
	var music := COMBAT if world.tick > 0 and world.get_winner() == SimWorld.NO_WINNER else QUIET
	if _audible and _music.stream != music:
		_music.stream = music
		_music.play()
	if world.siege != null:
		_warn(world.siege)
	var elapsed := delta * ticker.time_scale
	if not ticker.paused:
		_time += delta
		_shake = move_toward(_shake, 0.0, delta * 25.0)
		for effect in _effects:
			effect.time -= elapsed
		_effects = _effects.filter(func(effect: Effect) -> bool: return effect.time > 0.0)
	camera.offset = Vector2(sin(_time * 97.0), cos(_time * 73.0) * 0.55) * _shake
	if _time > _subtitle_until:
		subtitle = ""
	_atmosphere.render(camera.visible_area(), world, world.tick + _alpha)
	_air.queue_redraw()
	queue_redraw()


func _warn(siege: SiegeBattle) -> void:
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	for machine in siege.machines:
		if (
			machine.profile.mode == &"ram"
			and machine.active()
			and machine.target_section == gate.index
			and machine.id > _alarm_machine
			and absf(machine.pos.x - siege.fortress.x) < 147.0
		):
			_alarm_machine = machine.id
			_play(ALARM, BattleSpace.project(machine.pos))
			_caption(ALARM)


func _caption(sound: AudioStreamWAV) -> void:
	_subtitle_until = _time + 2.5
	if sound == ALARM:
		subtitle = "Alarm: ram at the gate"
	elif sound == IMPACT:
		subtitle = "Artillery impact"
	elif sound == SHOT:
		subtitle = "Gunfire"
	else:
		subtitle = "A soldier cries out"


func _play(sound: AudioStreamWAV, point: Vector2) -> void:
	if not _audible:
		return
	var voice := _voices[_voice % VOICES]
	voice.stop()
	voice.stream = sound
	voice.position = point
	voice.pitch_scale = 0.92 + float(_voice % 5) * 0.044
	voice.volume_db = -11.0 if sound == CRY else -6.0
	voice.play()
	_voice = (_voice + 1) % 50


func _draw() -> void:
	if _world == null:
		return
	var time := float(_world.tick) + _alpha
	BattleAtmosphere.lamplight(self, _world, time)
	BattlePainter.markers(self, _world, _selection, _alpha)
	BattlePainter.projectiles(self, _world, time)
	if _world.siege != null:
		SiegeFlightArt.paint(self, _world.siege, time, int(_world.attacker_controlled))
	for effect in _effects:
		_paint(effect)
	var team := int(_world.attacker_controlled)
	var zoom := get_global_transform_with_canvas().get_scale().x
	var size := clampf(12.5 / maxf(zoom, 0.1), 6.0, 34.0)
	for unit in _world.units:
		if HeroMarker.is_hero(unit, team):
			var foot := BattleSpace.unit_position(unit, _alpha)
			var at := foot - Vector2(0, 56 + size)
			draw_line(at + Vector2(0, size), foot - Vector2(0, 51), HeroMarker.GOLD, 1.6, true)
			HeroMarker.draw_on(self, at, size)


func _paint_flyers() -> void:
	if _world == null:
		return
	var time := float(_world.tick) + _alpha
	for unit in _world.units:
		if unit.def.has_tag(&"flyer"):
			var squad := _world.get_squad(unit.squad_id)
			_flyers.paint(
				_air,
				unit.def.id,
				BattleSpace.unit_position(unit, _alpha),
				squad.facing.x,
				time,
				unit.id
			)


func _paint(effect: Effect) -> void:
	var k := 1.0 - effect.time / effect.lifetime
	var p := effect.point
	match effect.type:
		SimEvent.Type.FIRE:
			SiegeEffects.muzzle(self, p, effect.direction, effect.lifetime - effect.time)
		SimEvent.Type.IMPACT:
			SiegeFlightArt.impact(self, p, k)
		_:
			draw_arc(p, 5.0 + k * 13.0, 0.0, TAU, 16, Color(1, 0.78, 0.39, 1.0 - k), 2.2)
