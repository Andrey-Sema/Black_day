class_name TalkView
extends Node2D
## Speech bubbles of battle chatter (0.15.0). Reads TALK events after runner.collect(); never
## writes to the simulation, so hiding bubbles changes nothing in a battle. A speaker off the
## screen gets no bubble (the line's effect was already applied by the simulation). Text keeps
## its size on the screen at any camera zoom; bubbles never cover the top bar or the command
## panel, push each other up instead of overlapping, fade in and out, and when there is no room
## the more important moment wins.

const STYLES: Array[String] = [
	"neutral", "cheer", "fear", "anger", "order", "joke", "threat", "odd"
]
const ROOT: String = "res://assets/art/ui/talk/"
## By intensity (GameOptions.talk_intensity 0..3): bubbles at once, and the least important
## moment shown (BattleTalk.PRIORITY).
const MAX_BUBBLES: Array[int] = [0, 2, 4, 7]
const MIN_PRIORITY: Array[int] = [99, 4, 2, 0]
const FONT_SIZE: int = 15
const WRAP: float = 230.0  ## widest line on the screen (px)
const MARGIN := Vector2(9.0, 6.0)
const HEAD: float = 74.0  ## from the feet to above the head (world px)
const FADE_IN: float = 0.15
const FADE_OUT: float = 0.45
const SCREEN_TOP: float = 70.0  ## screen px kept free for the top bar
const SCREEN_BOTTOM: float = 230.0  ## and for the command panel
const TEXT_DARK := Color(0.15, 0.1, 0.07)
const TEXT_LIGHT := Color(0.95, 0.9, 0.82)
## Winks at a pause (view only, its own dice): after a pause this long, rarely, a soldier on
## screen wonders about it. Never more often than PAUSE_COOLDOWN.
const PAUSE_LONG: float = 8.0
const PAUSE_COOLDOWN: float = 300.0
const PAUSE_LINES: Array[String] = [
	"Why does time stop sometimes?",
	"Did everyone just freeze, or was it me?",
	"The commander is thinking. Or making tea.",
]

var intensity: int = 2
var meta: bool = true
var bubbles: Array[Bubble] = []
## Bubbles shown since the start (for tests and the load report).
var shown: int = 0
## Bubbles mumbled aloud.
var babble := Babble.new()
var _pool: Array[Bubble] = []
var _bodies: Array[StyleBoxTexture] = []
var _tails: Array[Texture2D] = []
var _time: float = 0.0
var _zoom: float = 1.0
var _screen: Rect2 = Rect2()
var _world: SimWorld
var _drawn: Dictionary[int, Vector2] = {}
var _dice := RandomNumberGenerator.new()
var _voiced: Dictionary[int, bool] = {}
var _wink_ready: float = 0.0
var _paused_for: float = 0.0


class Bubble:
	extends RefCounted
	var squad_id: int
	var unit_id: int
	var text: String
	var style: int
	var priority: int
	var born: float
	var until: float
	var foot: Vector2


func _init() -> void:
	z_index = 7
	for name in STYLES:
		var box := StyleBoxTexture.new()
		box.texture = load(ROOT + "bubble_%s.png" % name) as Texture2D
		box.set_texture_margin_all(18.0)
		_bodies.append(box)
		_tails.append(load(ROOT + "tail_%s.png" % name) as Texture2D)
	_dice.seed = 1
	add_child(babble)


## The player's chatter options (visual only).
func configure(options: GameOptions) -> void:
	intensity = options.talk_intensity
	meta = options.talk_meta
	babble.enabled = options.talk_voices
	if not babble.enabled:
		babble.reset()


func reset() -> void:
	for bubble in bubbles:
		_pool.append(bubble)
	bubbles.clear()
	babble.reset()
	_voiced.clear()
	queue_redraw()


## TALK events of the last ticks. [param visible] is the world area on the screen.
func events(messages: Array[SimEvent], world: SimWorld, visible: Rect2) -> void:
	_world = world
	if intensity <= 0:
		return
	for event in messages:
		if event.type != SimEvent.Type.TALK:
			continue
		if not _voiced.has(event.source_id):  # a voice heard in this battle: bake it early
			_voiced[event.source_id] = true
			babble.prepare(voice_of(event.source_id))
		if event.priority < MIN_PRIORITY[intensity]:
			continue
		var unit := world.get_unit(event.target_id)
		var foot := (
			BattleSpace.unit_position(unit, 1.0)
			if unit != null
			else BattleSpace.project(event.from)
		)
		if not visible.grow(-40.0).has_point(foot):
			continue  # off the screen: no bubble, the words did their work anyway
		var text := event.plain if event.wink and not meta else event.line
		if text.is_empty():
			continue
		_add(event.source_id, event.target_id, tr(text), event.amount, event.priority, foot)


## Once a frame: ages the bubbles, remembers where the speakers stand, and notices pauses.
func update(
	delta: float, world: SimWorld, drawn: Dictionary[int, Vector2], camera: Camera2D, paused: bool
) -> void:
	_time += delta
	_world = world
	_drawn = drawn
	_zoom = maxf(0.2, camera.zoom.x)
	var size := get_viewport_rect().size / _zoom
	_screen = Rect2(camera.get_screen_center_position() - size * 0.5, size)
	if paused:
		_paused_for += delta
	elif _paused_for > 0.0:
		after_pause(_paused_for, world, _screen)
		_paused_for = 0.0
	var expired := false
	for i in range(bubbles.size() - 1, -1, -1):
		if bubbles[i].until <= _time:
			_pool.append(bubbles[i])
			bubbles.remove_at(i)
			expired = true
	babble.update(delta, _zoom)
	for bubble in bubbles:
		var speaker: Vector2 = _drawn.get(bubble.unit_id, bubble.foot)
		babble.place(bubble.squad_id, speaker)
	if not bubbles.is_empty() or expired:
		queue_redraw()


## After a long pause the player took: now and then a soldier on screen remarks on it.
func after_pause(seconds: float, world: SimWorld, visible: Rect2) -> void:
	if not meta or intensity <= 0 or seconds < PAUSE_LONG or _time < _wink_ready:
		return
	if _dice.randf() >= 0.25:
		return
	for squad in world.squads:
		if squad.team != 0 or squad.members.is_empty() or squad.routed:
			continue
		var unit := squad.members[0]
		var foot := BattleSpace.unit_position(unit, 1.0)
		if visible.grow(-60.0).has_point(foot):
			var line := PAUSE_LINES[_dice.randi_range(0, PAUSE_LINES.size() - 1)]
			_add(squad.id, unit.id, tr(line), BattleTalk.Style.NEUTRAL, 1, foot)
			_wink_ready = _time + PAUSE_COOLDOWN
			return


func _add(squad: int, unit: int, text: String, style: int, priority: int, foot: Vector2) -> void:
	for bubble in bubbles:
		if bubble.squad_id == squad:
			babble.hush(squad)
			bubbles.erase(bubble)
			_pool.append(bubble)
			break
	if bubbles.size() >= MAX_BUBBLES[intensity]:
		var weakest := 0
		for i in bubbles.size():
			if bubbles[i].priority < bubbles[weakest].priority:
				weakest = i
		if bubbles[weakest].priority > priority:
			return  # no room, and the moments on screen matter more
		babble.hush(bubbles[weakest].squad_id)
		_pool.append(bubbles[weakest])
		bubbles.remove_at(weakest)
	var bubble: Bubble = _pool.pop_back() if not _pool.is_empty() else Bubble.new()
	bubble.squad_id = squad
	bubble.unit_id = unit
	bubble.text = text
	bubble.style = clampi(style, 0, STYLES.size() - 1)
	bubble.priority = priority
	bubble.born = _time
	bubble.until = _time + 2.2 + text.length() * 0.035
	bubble.foot = foot
	bubbles.append(bubble)
	shown += 1
	babble.zoom = _zoom
	babble.say(squad, voice_of(squad), text, style, priority, foot, bubble.until - _time - FADE_OUT)
	queue_redraw()


## The voice squad [param squad_id] mumbles with: its talk profile's (a veteran of the line
## speaks as a veteran), the default voice for a squad without one.
func voice_of(squad_id: int) -> VoiceCatalog.Voice:
	if _world == null or _world.db == null or _world.db.voices == null:
		return null
	var voices := _world.db.voices
	var squad := _world.get_squad(squad_id)
	if squad == null or squad.def == null or _world.db.talk == null:
		return voices.voice_for(&"")
	var profile := _world.db.talk.profile_of(squad.def)
	if profile == null:
		return voices.voice_for(&"")
	if _world.talk != null:
		profile = _world.talk.voice(squad, profile)
	return voices.voice_for(profile.id)


func _draw() -> void:
	if bubbles.is_empty():
		return
	var font := ThemeDB.fallback_font
	var scale := 1.0 / _zoom
	var size_px := roundi(FONT_SIZE * 1.0)
	var keep := _screen
	keep.position.y += SCREEN_TOP * scale
	keep.size.y -= (SCREEN_TOP + SCREEN_BOTTOM) * scale
	var placed: Array[Rect2] = []
	var order := bubbles.duplicate()
	order.sort_custom(func(a: Bubble, b: Bubble) -> bool: return a.foot.y > b.foot.y)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for bubble: Bubble in order:
		if _drawn.has(bubble.unit_id):
			bubble.foot = _drawn[bubble.unit_id]
		var alpha := _alpha(bubble)
		var lines := _wrap(font, bubble.text, size_px)
		var width := 0.0
		for line in lines:
			width = maxf(
				width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
			)
		var line_height := font.get_height(size_px)
		var box_size := (Vector2(width, line_height * lines.size()) + MARGIN * 2.0) * scale
		var anchor := bubble.foot + Vector2(0.0, -HEAD)
		var rect := Rect2(anchor - Vector2(box_size.x * 0.5, box_size.y + 10.0 * scale), box_size)
		for other in placed:
			if rect.intersects(other):
				rect.position.y = other.position.y - rect.size.y - 3.0 * scale
		rect.position = rect.position.clamp(keep.position, keep.end - rect.size)
		placed.append(rect)
		var tint := Color(1, 1, 1, alpha)
		_bodies[bubble.style].modulate_color = tint
		# The whole bubble is drawn at screen scale: its nine-slice margins keep their size.
		draw_set_transform(rect.position, 0.0, Vector2(scale, scale))
		var local := Rect2(Vector2.ZERO, rect.size / scale)
		draw_style_box(_bodies[bubble.style], local)
		var tail_x := clampf((anchor.x - rect.position.x) / scale, 14.0, local.size.x - 14.0)
		draw_texture_rect(
			_tails[bubble.style],
			Rect2(Vector2(tail_x - 10.0, local.size.y - 2.0), Vector2(20, 14)),
			false,
			tint
		)
		var color := TEXT_LIGHT if STYLES[bubble.style] == "threat" else TEXT_DARK
		color.a = alpha
		for i in lines.size():
			draw_string(
				font,
				MARGIN + Vector2(0.0, line_height * i + font.get_ascent(size_px)),
				lines[i],
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				size_px,
				color
			)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _alpha(bubble: Bubble) -> float:
	var age := _time - bubble.born
	var left := bubble.until - _time
	return clampf(minf(age / FADE_IN, left / FADE_OUT), 0.0, 1.0)


## [param text] cut into lines no wider than WRAP on the screen.
static func _wrap(font: Font, text: String, size: int) -> PackedStringArray:
	var lines: PackedStringArray = []
	var current := ""
	for word in text.split(" ", false):
		var trial := word if current.is_empty() else current + " " + word
		if (
			not current.is_empty()
			and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > WRAP
		):
			lines.append(current)
			current = word
		else:
			current = trial
	if not current.is_empty():
		lines.append(current)
	return lines
