class_name BattleFeedback
extends Node2D

## The wind over the field, under the music while a battle lasts.
const WIND := preload("res://assets/audio/ambience_wind.ogg")
const QUIET := preload("res://assets/audio/music_quiet.ogg")
const COMBAT := preload("res://assets/audio/music_combat.ogg")
## Battle music for each enemy faction; other battles use COMBAT.
const THEMES: Dictionary[String, AudioStream] = {
	"barons": preload("res://assets/audio/music_barons.ogg"),
	"empire": preload("res://assets/audio/music_empire.ogg"),
	"horde": preload("res://assets/audio/music_horde.ogg"),
	"undead": preload("res://assets/audio/music_undead.ogg"),
	"beasts": preload("res://assets/audio/music_beasts.ogg"),
}
const TENSION := preload("res://assets/audio/music_tension.ogg")
const VICTORY := preload("res://assets/audio/music_victory.ogg")
const DEFEAT := preload("res://assets/audio/music_defeat.ogg")
const BREATH_FLAMES: int = 9
## Music loudness (dB), and how far it steps back while a mumbled line is heard (Babble).
const MUSIC_DB: float = -21.0
const MUSIC_DUCK_DB: float = -7.0
const VOICES: int = 10
## Marks are taken for soldiers this far around the visible area (px), on SoldierArt's grid.
const SNAPSHOT_MARGIN: float = 160.0
## Arrows, sparks and hero shields are drawn this far around the visible area (px): each
## reaches well under this from its point (a shield ~90 px above the feet).
const DRAW_MARGIN: float = 160.0
## Before the camera is known: the whole canvas (a finite rect: INF sizes make NaN ends).
const EVERYWHERE := Rect2(-1e9, -1e9, 2e9, 2e9)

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
var _wind := AudioStreamPlayer.new()
var _din := AudioStreamPlayer.new()
## How fierce the fighting is (0..1): each blow or death adds, it fades in seconds.
var _heat: float = 0.0
## How far the music has stepped back for a line (0..1, eased).
var _duck: float = 0.0
var _zoom: float = 1.0
var _voice: int = 0
## The last tick whose artillery launches were heard (siege shots carry their start tick).
var _launch_tick: int = -1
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
## The snapshot lists the wounded, the heroes and the shields, so that a frame without a
## selection does not walk every soldier twice (docs/performance/ANDROID_MARKS.md; on every
## platform since docs/performance/FRAME_GAP.md).
var _index_marks: bool = true
var _captured: SimWorld
var _tower_weapons: Node2D
## The tower-weapon layer has something on it (a catapult or ballista was drawn last time).
var _weapons_drawn: bool = false
var _tower_casters: Node2D
var _atmosphere := BattleAtmosphere.new()
var _expedition_signs := ExpeditionCampArt.Signs.new()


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
	_moving.name = "Moving"
	_air.name = "Air"
	_moving.draw.connect(_paint_moving)
	add_child(_moving)  # first child: drawn right over this node, under the weather
	_air.z_as_relative = false
	_air.z_index = 1
	_air.draw.connect(_paint_flyers)
	add_child(_air)
	_tower_weapons = Node2D.new()
	_tower_weapons.name = "TowerWeapons"
	_tower_weapons.z_as_relative = false
	_tower_weapons.z_index = -1  # above the cached tower hulls, below troops and weather
	_tower_weapons.draw.connect(_paint_tower_weapons)
	add_child(_tower_weapons)
	_tower_casters = Node2D.new()
	_tower_casters.z_as_relative = false
	_tower_casters.z_index = -1
	_tower_casters.draw.connect(_paint_tower_casters)
	add_child(_tower_casters)
	add_child(_atmosphere)
	add_child(_expedition_signs)
	talk.z_as_relative = false
	add_child(talk)
	add_child(_music)
	add_child(_wind)
	add_child(_din)
	# The dummy driver never mixes, so stopped playbacks are never released: stay silent.
	_audible = DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
	if not _audible:
		return
	_music.volume_db = MUSIC_DB
	_music.bus = GameOptions.MUSIC_BUS
	_music.finished.connect(_loop_music)
	_wind.stream = WIND
	_wind.volume_db = -12.0
	_wind.bus = GameOptions.EFFECTS_BUS
	_wind.finished.connect(_wind.play)
	_din.stream = BattleSounds.DIN
	_din.volume_db = -80.0
	_din.bus = GameOptions.EFFECTS_BUS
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
	if _wind.finished.is_connected(_wind.play):
		_wind.finished.disconnect(_wind.play)
	_wind.stop()
	_wind.stream = null
	_din.stop()
	_din.stream = null
	for voice in _voices:
		voice.stop()
		voice.stream = null


## The music (dB) while lines are heard [param duck] (0..1): a voice is not drowned by it.
static func music_volume(duck: float) -> float:
	return MUSIC_DB + MUSIC_DUCK_DB * clampf(duck, 0.0, 1.0)


func reset() -> void:
	_effects.clear()
	_duck = 0.0
	_alarm_machine = -1
	_launch_tick = -1
	_heat = 0.0
	_shake = 0.0
	_talk_queue.clear()
	talk.reset()
	_expedition_signs.collect(null)
	_snapshot.reset()
	_captured = null


func events(messages: Array[SimEvent], camera: BattleCamera) -> void:
	_talk_queue.append_array(messages)
	var camera_position := camera.position
	_zoom = camera.zoom.x
	var shown := camera.visible_area()
	var played := 0
	for event in messages:
		var point := BattleSpace.project(event.to, event.target_z)
		var sound := ""
		var accent := false
		match event.type:
			SimEvent.Type.FIRE:
				if event.projectile_kind == UnitDef.Projectile.BULLET:
					point = BattleSpace.project(event.from, event.source_z)
					var direction := -1.0 if event.to.x < event.from.x else 1.0
					point += Vector2(direction * 28.0, -19.0)
					sound = "musket"
					_effects.append(
						Effect.new(event.type, point, SiegeEffects.MUZZLE_LIFETIME, direction)
					)
				elif event.projectile_kind != UnitDef.Projectile.NONE:
					point = BattleSpace.project(event.from, event.source_z)
					sound = "bow"
			SimEvent.Type.HIT, SimEvent.Type.BRACED, SimEvent.Type.CHARGE:
				sound = BattleSounds.sound_of_blow(event)
				var spark := Effect.new(
					event.type, point - Vector2(0, 18), 0.45 if event.critical else 0.24
				)
				spark.critical = event.critical
				spark.amount = event.amount
				_effects.append(spark)
				accent = event.critical
				_heat += 0.02
			SimEvent.Type.DIED:
				sound = "death"
				_heat += 0.05
			SimEvent.Type.IMPACT:
				sound = "impact"
				_effects.append(Effect.new(event.type, point, 0.57))
				var distance := point.distance_to(camera_position)
				_shake = maxf(_shake, 6.5 * (1.0 - clampf(distance / 700.0, 0.0, 1.0)))
			SimEvent.Type.BREATH:
				sound = "dragon_fire"
				_breath(event)
		if sound != "" and played < 6 and BattleSounds.heard(sound, point, shown, _zoom):
			_play(sound, point, accent)
			_caption(sound)
			played += 1
	_heat = minf(_heat, 1.0)
	while _effects.size() > 220:
		_effects.pop_front()


## Engines and towers firing (view only: shots carry the tick they left at). The flash
## uses the same painted launch point as the projectile, even with audio muted.
func _launches(world: SimWorld, camera: BattleCamera) -> void:
	if world.tick < _launch_tick:  # another battle or a rewound replay: hear from now on
		_launch_tick = world.tick - 1
	if world.siege == null or world.tick <= _launch_tick:
		return
	var siege := world.siege
	var played := 0
	var shown := camera.visible_area()
	var flashes := shown.grow(64.0)
	for shot in siege.shots:
		if shot.start_tick <= _launch_tick or shot.start_tick > world.tick:
			continue
		var point := BattleSpace.project(shot.origin)
		if shot.team == 0 and shot.kind != SiegeShot.Target.RICOCHET:
			if shot.look in TowerArt.POWDER_LOOKS and flashes.has_point(point):
				var offset := SiegeFlightArt.muzzle_offset(siege, shot)
				if not offset.is_zero_approx() and _effects.size() < 220:
					var at := SiegeFlightArt.flight(shot, shot.start_tick, offset)
					var direction := SiegeFlightArt.launch_bearing(siege, shot)
					_effects.append(
						Effect.new(SimEvent.Type.FIRE, at, SiegeEffects.MUZZLE_LIFETIME, direction)
					)
		if _audible and played < 3:
			var sound := BattleSounds.sound_of_launch(shot)
			if BattleSounds.heard(sound, point, shown, camera.zoom.x):
				_play(sound, point)
				played += 1
	_launch_tick = world.tick


## A dragon's fire line: a chain of short-lived flames from the beast to the end of reach.
func _breath(event: SimEvent) -> void:
	for i in BREATH_FLAMES:
		var share := float(i + 1) / BREATH_FLAMES
		var ground := event.from.lerp(event.to, share)
		var height := lerpf(event.source_z, 0.0, share)
		_effects.append(Effect.new(SimEvent.Type.BREATH, BattleSpace.project(ground, height), 0.9))


func update(
	world: SimWorld,
	selection: Selection,
	ticker: FixedTicker,
	camera: BattleCamera,
	delta: float,
	camp_kit: CampFactionArt.Kit = CampFactionArt.Kit.LEGACY
) -> void:
	_world = world
	_selection = selection
	_expedition_signs.collect(
		world.assault_player.field_camp if world.assault_player != null else null, camp_kit
	)
	_alpha = ticker.drawn_alpha
	_shown = camera.visible_area()
	var cull := SoldierArt._snapped(_shown.grow(SNAPSHOT_MARGIN))
	if world != _captured or _snapshot.stale(world.tick, cull):
		_snapshot.capture(world, cull, _index_marks)
		_captured = world
	talk.events(_talk_queue, world, _shown)
	_talk_queue.clear()
	var drawn: Dictionary[int, Vector2] = soldiers.drawn if soldiers != null else {}
	talk.update(delta, world, drawn, camera, ticker.paused)
	var music := pick_music(world)
	if _audible and _music.stream != music:
		_music.stream = music
		_music.play()
	if _audible and not _wind.playing:
		_wind.play()
	_launches(world, camera)
	if _audible and not _din.playing:
		_din.play()
	if world.siege != null:
		_warn(world.siege)
	_animate(ticker, camera, delta)
	_atmosphere.render(camera.visible_area(), world, world.tick + _alpha)
	_tower_weapons.visible = world.siege != null
	if _tower_weapons.visible:
		# Most keeps have no catapult or ballista: then the layer is cleared once and left.
		var armed := has_tower_weapons(world.siege)
		if armed or _weapons_drawn:
			_tower_weapons.queue_redraw()
		_weapons_drawn = armed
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
		_heat = move_toward(_heat, 0.0, delta * 0.12)
		for effect in _effects:
			effect.time -= elapsed
		_effects = _effects.filter(func(effect: Effect) -> bool: return effect.time > 0.0)
	camera.offset = Vector2(sin(_time * 97.0), cos(_time * 73.0) * 0.55) * _shake
	if _time > _subtitle_until:
		subtitle = ""
	_zoom = camera.zoom.x
	if _audible:
		_din.volume_db = BattleSounds.din_volume(_heat, _zoom)
	_duck = move_toward(_duck, talk.babble.heard_share(), delta * 4.0)
	if _audible:
		_music.volume_db = music_volume(_duck)
	_air.queue_redraw()
	_moving.queue_redraw()
	if _tower_casters.visible != (not _snapshot.caster_decks.is_empty()):
		_tower_casters.visible = not _snapshot.caster_decks.is_empty()
	if _tower_casters.visible:
		_tower_casters.queue_redraw()


## The music for the moment: quiet before the battle, the enemy faction's theme while it
## lasts, a tense loop while the gate is about to break, then a fanfare or a lament.
static func pick_music(world: SimWorld) -> AudioStream:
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
	var wall := siege.fortress
	for gate in wall.gates:
		if (wall.west_field or gate.index == wall.gate_index) and gate.hp > 0:
			if gate.hp * 3 <= gate.max_hp:
				return true
	for machine in siege.machines:
		if machine.profile.mode == &"ram" and machine.state == SiegeMachine.State.WORK:
			if _alarm_gate(wall, machine.target_section) != null:
				return true
	return false


## Loops repeat; the fanfare and the lament play once.
func _loop_music() -> void:
	if _music.stream != VICTORY and _music.stream != DEFEAT:
		_music.play()


static func _alarm_gate(wall: SiegeFortress, index: int) -> SiegeSegment:
	if not wall.west_field and index != wall.gate_index:
		return null
	var gate := wall.segment(index)
	return gate if gate != null and gate.gate and gate.hp > 0 else null


func _warn(siege: SiegeBattle) -> void:
	var wall := siege.fortress
	for machine in siege.machines:
		if machine.profile.mode != &"ram" or not machine.active() or machine.id <= _alarm_machine:
			continue
		var gate := _alarm_gate(wall, machine.target_section)
		if gate == null or absf(machine.pos.x - wall.center(gate).x) >= 147.0:
			continue
		_alarm_machine = machine.id
		_play("alarm", BattleSpace.project(machine.pos))
		_caption("alarm")


func _caption(sound: String) -> void:
	var text := ""
	match sound:
		"alarm":
			text = "Alarm: ram at the gate"
		"impact":
			text = "Artillery impact"
		"musket":
			text = "Gunfire"
		"death":
			text = "A soldier cries out"
		"dragon_fire":
			text = "Dragon fire"
	if text != "":
		subtitle = text
		_subtitle_until = _time + 2.5


## [param accent]: a critical hit rings higher and louder than an ordinary blow.
func _play(sound: String, point: Vector2, accent: bool = false) -> void:
	if not _audible:
		return
	var takes := BattleSounds.bank(sound)
	var voice := _voices[_voice % VOICES]
	voice.stop()
	voice.stream = takes[_voice % takes.size()]
	voice.position = point
	voice.pitch_scale = 0.92 + float(_voice % 5) * 0.044
	voice.volume_db = BattleSounds.LOUDNESS[sound] + linear_to_db(BattleSounds.level(sound, _zoom))
	# Fades towards the screen's edge: half its width is about the distance heard.
	voice.max_distance = maxf(400.0, 900.0 / maxf(_zoom, 0.1))
	if sound == "alarm":  # a warning: heard wherever the camera is
		voice.max_distance = 100000.0
	if accent:
		voice.pitch_scale *= 1.15
		voice.volume_db += 3.0
	voice.play()
	_voice = (_voice + 1) % 60


func _draw() -> void:
	if _world == null:
		return
	var commander := _world.commander
	if commander != null and _world.tick < commander.smoke_until:
		var time := float(_world.tick) + _alpha
		var radius := commander.rules.smoke_radius
		var rate := float(SimWorld.TICK_RATE)
		SmokeScreenArt.paint(self, commander.smoke, radius, time, commander.smoke_until, rate)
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
	# Nothing shown yet (no update): draw it all, as before the camera was known.
	var area := _shown.grow(DRAW_MARGIN) if _shown.has_area() else EVERYWHERE
	BattlePainter.markers(canvas, snapshot, _selection, _alpha, drawn, _shown)
	BattlePainter.projectiles(canvas, snapshot.arrows, snapshot.arrow_count, time, area)
	SiegeFlightArt.paint(canvas, snapshot.shots, snapshot.muzzles, time, snapshot.team)
	for effect in _effects:
		if area.has_point(effect.point):
			_paint(canvas, effect)
	var zoom := get_global_transform_with_canvas().get_scale().x
	var size := clampf(12.5 / maxf(zoom, 0.1), 6.0, 34.0)
	if snapshot.indexed_marks:
		for i in snapshot.shield_marks:
			_paint_shield(snapshot, drawn, i, size, area)
		return
	for i in snapshot.ids.size():
		if snapshot.kinds[i] & BattleSnapshot.SHIELD:
			_paint_shield(snapshot, drawn, i, size, area)


func _paint_shield(
	snapshot: BattleSnapshot, drawn: Dictionary[int, Vector2], i: int, size: float, area: Rect2
) -> void:
	var id := snapshot.ids[i]
	var foot: Vector2 = drawn[id] if drawn.has(id) else snapshot.mark_position(i, _alpha)
	if not area.has_point(foot):
		return
	var at := foot - Vector2(0, 56 + size)
	_moving.draw_line(at + Vector2(0, size), foot - Vector2(0, 51), HeroMarker.GOLD, 1.6, true)
	HeroMarker.draw_on(_moving, at, size)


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


## A standing catapult or ballista on the wall or the field: the weapon layer has work.
static func has_tower_weapons(siege: SiegeBattle) -> bool:
	for tower: SiegeTower in siege.towers.values():
		if TowerArt.has_weapon(tower):
			return true
	for tower in siege.works.towers:
		if TowerArt.has_weapon(tower):
			return true
	return false


func _paint_tower_casters() -> void:
	var time := float(_snapshot.tick) + _alpha
	for deck in _snapshot.caster_decks:
		if deck.body.intersects(_shown):
			TowerCasterArt.paint(_tower_casters, deck, time)


func _paint_tower_weapons() -> void:
	if _world == null or _world.siege == null:
		return
	var siege := _world.siege
	var light := BattleLight.at(_world.front)
	var area := _shown.grow(175.0)
	var sites := siege.towers.keys()
	sites.sort()
	for site: int in sites:
		# A tower's foot costs ~20 us (its place in the row): only for the towers drawn here.
		if not TowerArt.has_weapon(siege.towers[site]):
			continue
		var foot := MarchFortress.tower_foot(siege, site)
		if area.has_point(foot):
			TowerArt.paint_weapon(
				_tower_weapons, foot, siege.towers[site], siege, _world.tick + _alpha, light
			)

	for tower in siege.works.towers:
		if not TowerArt.has_weapon(tower):
			continue
		var foot := FieldWorksArt.tower_foot(siege, tower)
		if area.has_point(foot):
			TowerArt.paint_weapon(_tower_weapons, foot, tower, siege, _world.tick + _alpha, light)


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
