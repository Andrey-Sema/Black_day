class_name BattleFeedback
extends Node2D

const SHOT := preload("res://assets/audio/shot.wav")
const HIT := preload("res://assets/audio/hit.wav")
const CRY := preload("res://assets/audio/cry.wav")
const ALARM := preload("res://assets/audio/alarm.wav")
const IMPACT := preload("res://assets/audio/impact.wav")
const QUIET := preload("res://assets/audio/quiet.wav")
const COMBAT := preload("res://assets/audio/combat.wav")
## Battle music for each enemy faction (tools/audio/build_music.py); other battles use COMBAT.
const THEMES: Dictionary[String, AudioStreamWAV] = {
	"barons": preload("res://assets/audio/music_barons.wav"),
	"empire": preload("res://assets/audio/music_empire.wav"),
	"horde": preload("res://assets/audio/music_horde.wav"),
	"undead": preload("res://assets/audio/music_undead.wav"),
	"beasts": preload("res://assets/audio/music_beasts.wav"),
}
const TENSION := preload("res://assets/audio/music_tension.wav")
const VICTORY := preload("res://assets/audio/music_victory.wav")
const DEFEAT := preload("res://assets/audio/music_defeat.wav")
const BREATH_FLAMES: int = 9
const VOICES: int = 10
## Marks are taken for soldiers this far around the visible area (px), on SoldierArt's grid.
const SNAPSHOT_MARGIN: float = 160.0

## Draws the soldiers; selection rings and health bars follow where it drew them (climbing
## over the wall, smoothed in a crowd).
var soldiers: SoldierArt
## Speech bubbles over the soldiers (0.15.0): fed with the same messages, drawn above them.
var talk := TalkView.new()
var subtitle: String = ""
var _subtitle_until: float = 0.0
var _audible: bool = true

var _voices: Array[AudioStreamPlayer2D] = []
var _music := AudioStreamPlayer.new()
var _voice: int = 0
var _talk_queue: Array[SimEvent] = []
var _shake: float = 0.0
var _time: float = 0.0
var _alarm_machine: int = -1
var _world: SimWorld
var _selection: Selection
var _alpha: float
## The visible part of the battlefield: markers of soldiers outside it are not drawn.
var _shown := Rect2()
var _effects: Array[Effect] = []
var _flyers := FlyerArt.new()
var _air := Node2D.new()
## What moves between ticks (marks, arrows, artillery flights, sparks, hero shields) is drawn
## here from [member _snapshot], every frame, held frames included (see hold()). This node
## itself draws only what needs the world: smoke and lamplight, on frames that have it.
var _moving := Node2D.new()
var _snapshot := BattleSnapshot.new()
var _captured: SimWorld
var _tower_weapons: Node2D
var _atmosphere := BattleAtmosphere.new()


class Effect:
	extends RefCounted
	var type: SimEvent.Type
	var point: Vector2
	var time: float
	var lifetime: float
	var direction: float
	var critical: bool = false  ## a crit: a bright star instead of the plain spark
	var amount: int = 0  ## damage of a crit, shown rising above the star

	func _init(kind: SimEvent.Type, at: Vector2, duration: float, facing: float = 1.0) -> void:
		type = kind
		point = at
		time = duration
		lifetime = duration
		direction = facing


func _ready() -> void:
	z_index = 4
	_moving.draw.connect(_paint_moving)
	add_child(_moving)  # first child: drawn right over this node, under the weather
	_air.z_as_relative = false
	_air.z_index = 1
	_air.draw.connect(_paint_flyers)
	add_child(_air)
	_tower_weapons = Node2D.new()
	_tower_weapons.z_as_relative = false
	_tower_weapons.z_index = -1  # above the cached tower hulls, below troops and weather
	_tower_weapons.draw.connect(_paint_tower_weapons)
	add_child(_tower_weapons)
	add_child(_atmosphere)
	talk.z_as_relative = false
	add_child(talk)
	add_child(_music)
	# The dummy driver never mixes, so stopped playbacks are never released: stay silent.
	_audible = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	if not _audible:
		return
	_music.volume_db = -23.0
	_music.bus = GameOptions.MUSIC_BUS
	_music.finished.connect(_loop_music)
	for i in VOICES:
		var sound := AudioStreamPlayer2D.new()
		sound.max_distance = 950.0
		sound.attenuation = 1.35
		sound.bus = GameOptions.EFFECTS_BUS
		add_child(sound)
		_voices.append(sound)


## Players still holding a stream at shutdown keep their playback alive and the engine
## reports leaked AudioStream instances, so every voice is stopped and released here.
func _exit_tree() -> void:
	if _music.finished.is_connected(_loop_music):
		_music.finished.disconnect(_loop_music)
	_music.stop()
	_music.stream = null
	for voice in _voices:
		voice.stop()
		voice.stream = null


func reset() -> void:
	_effects.clear()
	_alarm_machine = -1
	_shake = 0.0
	_talk_queue.clear()
	talk.reset()
	_snapshot.reset()
	_captured = null


func events(messages: Array[SimEvent], camera_position: Vector2) -> void:
	_talk_queue.append_array(messages)
	var played := 0
	for event in messages:
		var point := BattleSpace.project(event.to, event.target_z)
		var sound: AudioStreamWAV
		var accent := false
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
				var spark := Effect.new(
					event.type, point - Vector2(0, 18), 0.45 if event.critical else 0.24
				)
				spark.critical = event.critical
				spark.amount = event.amount
				_effects.append(spark)
				accent = event.critical
			SimEvent.Type.DIED:
				sound = CRY
			SimEvent.Type.IMPACT:
				sound = IMPACT
				_effects.append(Effect.new(event.type, point, 0.57))
				var distance := point.distance_to(camera_position)
				_shake = maxf(_shake, 6.5 * (1.0 - clampf(distance / 700.0, 0.0, 1.0)))
			SimEvent.Type.BREATH:
				sound = IMPACT
				_breath(event)
		if sound != null and played < 6 and point.distance_squared_to(camera_position) < 950.0 ** 2:
			_play(sound, point, accent)
			if sound == SHOT or sound == IMPACT or sound == CRY:
				_caption(sound)
			played += 1
	while _effects.size() > 220:
		_effects.pop_front()


## A dragon's fire line: a chain of short-lived flames from the beast to the end of reach.
func _breath(event: SimEvent) -> void:
	for i in BREATH_FLAMES:
		var share := float(i + 1) / BREATH_FLAMES
		var ground := event.from.lerp(event.to, share)
		var height := lerpf(event.source_z, 0.0, share)
		_effects.append(Effect.new(SimEvent.Type.BREATH, BattleSpace.project(ground, height), 0.9))


func update(
	world: SimWorld, selection: Selection, ticker: FixedTicker, camera: BattleCamera, delta: float
) -> void:
	_world = world
	_selection = selection
	_alpha = ticker.drawn_alpha
	_shown = camera.visible_area()
	var cull := SoldierArt._snapped(_shown.grow(SNAPSHOT_MARGIN))
	if world != _captured or _snapshot.stale(world.tick, cull):
		_snapshot.capture(world, cull)
		_captured = world
	talk.events(_talk_queue, world, _shown)
	_talk_queue.clear()
	var drawn: Dictionary[int, Vector2] = soldiers.drawn if soldiers != null else {}
	talk.update(delta, world, drawn, camera, ticker.paused)
	var music := pick_music(world)
	if _audible and _music.stream != music:
		_music.stream = music
		_music.play()
	if world.siege != null:
		_warn(world.siege)
	_animate(ticker, camera, delta)
	_atmosphere.render(camera.visible_area(), world, world.tick + _alpha)
	_tower_weapons.visible = world.siege != null
	if _tower_weapons.visible:
		_tower_weapons.queue_redraw()
	queue_redraw()


## A frame without the world (BattleSession._hold_frame): marks, arrows, flights, sparks and
## flyers go on from the last snapshot at [param alpha]; smoke, lamplight, tower weapons,
## the weather and speech bubbles keep what they last drew.
func hold(alpha: float, ticker: FixedTicker, camera: BattleCamera, delta: float) -> void:
	if _world == null:
		return
	_alpha = alpha
	_shown = camera.visible_area()
	_animate(ticker, camera, delta)


## Frame time for the sparks and the camera shake, and the redraw of the moving layers.
func _animate(ticker: FixedTicker, camera: BattleCamera, delta: float) -> void:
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
	_air.queue_redraw()
	_moving.queue_redraw()


## The music for the moment: quiet before the battle, the enemy faction's theme while it
## lasts, a tense loop while the gate is about to break, then a fanfare or a lament.
static func pick_music(world: SimWorld) -> AudioStreamWAV:
	var winner := world.get_winner()
	if winner != SimWorld.NO_WINNER:
		if winner == SimWorld.DRAW:
			return QUIET
		return VICTORY if winner == (1 if world.attacker_controlled else 0) else DEFEAT
	if world.tick == 0:
		return QUIET
	if world.siege != null and gate_in_danger(world.siege):
		return TENSION
	if world.front != null:
		return THEMES.get(world.front.faction_id, COMBAT)
	return COMBAT


## A ram is battering the gate, or the gate has a third of its strength left.
static func gate_in_danger(siege: SiegeBattle) -> bool:
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	if gate.hp <= 0:
		return false
	if gate.hp * 3 <= gate.max_hp:
		return true
	for machine in siege.machines:
		if (
			machine.profile.mode == &"ram"
			and machine.state == SiegeMachine.State.WORK
			and machine.target_section == gate.index
		):
			return true
	return false


## Loops repeat; the fanfare and the lament play once.
func _loop_music() -> void:
	if _music.stream != VICTORY and _music.stream != DEFEAT:
		_music.play()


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


## [param accent]: a critical hit rings higher and louder than an ordinary blow.
func _play(sound: AudioStreamWAV, point: Vector2, accent: bool = false) -> void:
	if not _audible:
		return
	var voice := _voices[_voice % VOICES]
	voice.stop()
	voice.stream = sound
	voice.position = point
	voice.pitch_scale = 0.92 + float(_voice % 5) * 0.044
	voice.volume_db = -11.0 if sound == CRY else -6.0
	if accent:
		voice.pitch_scale *= 1.3
		voice.volume_db += 3.0
	voice.play()
	_voice = (_voice + 1) % 50


func _draw() -> void:
	if _world == null:
		return
	var commander := _world.commander
	if commander != null and _world.tick < commander.smoke_until:
		var smoke := BattleSpace.project(commander.smoke)
		draw_set_transform(smoke, 0.0, BattleSpace.PROJECTION.get_scale())
		draw_circle(Vector2.ZERO, commander.rules.smoke_radius, Color(0.66, 0.67, 0.65, 0.36))
		draw_set_transform(Vector2.ZERO)
	BattleAtmosphere.lamplight(self, _world, float(_world.tick) + _alpha)
	var incidents := _world.siege.incidents if _world.siege != null else null
	if incidents != null and incidents.barn_gold > 0 and not incidents.barn_taken:
		_purse(BattleSpace.project(incidents.barn_spot))


## The purse by the old barn (SiegeIncidents.barn_*), glinting so that it is noticed.
func _purse(foot: Vector2) -> void:
	draw_set_transform(foot, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 10.0, Color(0, 0, 0, 0.3))
	draw_set_transform(Vector2.ZERO)
	draw_circle(foot + Vector2(0, -8), 8.0, Color("7a5530"))
	draw_rect(Rect2(foot + Vector2(-3, -19), Vector2(6, 5)), Color("6a4828"))
	draw_line(foot + Vector2(-4, -15), foot + Vector2(4, -15), Color("d8b46a"), 1.6)
	var glint := 0.5 + 0.5 * sin(_time * 4.0)
	draw_circle(foot + Vector2(3, -11), 1.8, Color(1, 0.9, 0.5, glint))


## Reads only the snapshot and this node's own state: it also runs on held frames.
func _paint_moving() -> void:
	if _world == null or _snapshot.tick < 0:
		return
	var canvas := _moving
	var snapshot := _snapshot
	var time := float(snapshot.tick) + _alpha
	var drawn: Dictionary[int, Vector2] = soldiers.drawn if soldiers != null else {}
	BattlePainter.markers(canvas, snapshot, _selection, _alpha, drawn, _shown)
	BattlePainter.projectiles(canvas, snapshot.arrows, snapshot.arrow_count, time)
	SiegeFlightArt.paint(canvas, snapshot.shots, snapshot.muzzles, time, snapshot.team)
	for effect in _effects:
		_paint(canvas, effect)
	var zoom := get_global_transform_with_canvas().get_scale().x
	var size := clampf(12.5 / maxf(zoom, 0.1), 6.0, 34.0)
	for i in snapshot.ids.size():
		if snapshot.kinds[i] & BattleSnapshot.SHIELD:
			var id := snapshot.ids[i]
			var foot: Vector2 = drawn[id] if drawn.has(id) else snapshot.mark_position(i, _alpha)
			var at := foot - Vector2(0, 56 + size)
			canvas.draw_line(
				at + Vector2(0, size), foot - Vector2(0, 51), HeroMarker.GOLD, 1.6, true
			)
			HeroMarker.draw_on(canvas, at, size)


func _paint_flyers() -> void:
	if _world == null or _snapshot.tick < 0:
		return
	var snapshot := _snapshot
	var time := float(snapshot.tick) + _alpha
	for i in snapshot.flyer_ids.size():
		var ground := snapshot.flyer_starts[i].lerp(snapshot.flyer_ends[i], _alpha)
		_flyers.paint(
			_air,
			snapshot.flyer_kinds[i],
			BattleSpace.project(ground, snapshot.flyer_heights[i]),
			snapshot.flyer_sides[i],
			time,
			snapshot.flyer_ids[i]
		)


func _paint_tower_weapons() -> void:
	if _world == null or _world.siege == null:
		return
	var siege := _world.siege
	var light := BattleLight.at(_world.front)
	var area := _shown.grow(175.0)
	var sites := siege.towers.keys()
	sites.sort()
	for site: int in sites:
		var foot := MarchFortress.site_at(siege.fortress, site)
		if area.has_point(foot):
			TowerArt.paint_weapon(
				_tower_weapons, foot, siege.towers[site], siege, _world.tick + _alpha, light
			)


func _paint(canvas: Node2D, effect: Effect) -> void:
	var k := 1.0 - effect.time / effect.lifetime
	var p := effect.point
	match effect.type:
		SimEvent.Type.FIRE:
			SiegeEffects.muzzle(canvas, p, effect.direction, effect.lifetime - effect.time)
		SimEvent.Type.BREATH:
			canvas.draw_circle(
				p, 7.0 + 16.0 * k, Color(1.0, 0.55 - 0.3 * k, 0.12, 0.85 * (1.0 - k))
			)
			canvas.draw_circle(p - Vector2(0, 10.0 * k), 4.0 + 6.0 * k, Color(1, 0.9, 0.5, 1.0 - k))
		SimEvent.Type.IMPACT:
			SiegeFlightArt.impact(canvas, p, k)
		_ when effect.critical:
			var glow := Color(1, 0.9, 0.35, 1.0 - k)
			canvas.draw_arc(p, 7.0 + k * 20.0, 0.0, TAU, 20, glow, 3.0)
			for i in 4:
				var ray := Vector2.from_angle(float(i) * TAU / 4.0 + PI / 4.0) * (9.0 + 15.0 * k)
				canvas.draw_line(p - ray, p + ray, glow, 2.4)
			if effect.amount > 0:
				var at := p + Vector2(-10.0, -18.0 - 22.0 * k)
				var font := ThemeDB.fallback_font
				var text := str(effect.amount)
				canvas.draw_string_outline(font, at, text, 0, -1, 18, 4, Color(0, 0, 0, glow.a))
				canvas.draw_string(font, at, text, 0, -1, 18, glow)
		_:
			canvas.draw_arc(p, 5.0 + k * 13.0, 0.0, TAU, 16, Color(1, 0.78, 0.39, 1.0 - k), 2.2)
