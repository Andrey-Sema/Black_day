class_name TalkView
extends Node2D
## Speech bubbles of battle chatter (0.15.0). Reads TALK events after runner.collect(); never
## writes to the simulation, so hiding bubbles changes nothing in a battle. A speaker off the
## screen gets no bubble (the line's effect was already applied by the simulation). Text keeps
## its size on the screen at any camera zoom. Important lines get the first clear positions
## near their speakers, outside the HUD.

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
const EDGE: float = 10.0
const TAIL: float = 12.0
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
var _profane_dialogue: bool = false
var _pool: Array[Bubble] = []
var _bodies: Array[StyleBoxTexture] = []
var _tails: Array[Texture2D] = []
var _time: float = 0.0
var _zoom: float = 1.0
var _screen: Rect2 = Rect2()
var _hud_areas: Array[Rect2] = []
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
	var lines: PackedStringArray
	var size: Vector2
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
	if _profane_dialogue and not options.profane_dialogue:
		reset()  # a rough line already on screen must disappear when consent is withdrawn
	_profane_dialogue = options.profane_dialogue
	babble.enabled = options.talk_voices
	if not babble.enabled:
		babble.reset()


func reserve_hud(areas: Array[Rect2]) -> void:
	_hud_areas = areas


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
		if _profane_dialogue and world.db.talk != null:
			text = world.db.talk.rough.get(text, text)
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
	var font := ThemeDB.fallback_font
	bubble.lines = _wrap(font, text, FONT_SIZE)
	var width := 0.0
	for line in bubble.lines:
		width = maxf(width, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x)
	bubble.size = Vector2(width, font.get_height(FONT_SIZE) * bubble.lines.size()) + MARGIN * 2.0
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
	var probe_at := Time.get_ticks_usec()
	_probe_draw()
	DrawProbe.add(DrawProbe.Slot.TALK, probe_at)


func _probe_draw() -> void:
	if bubbles.is_empty():
		return
	var canvas := get_global_transform_with_canvas()
	var bounds := get_viewport_rect().grow(-EDGE)
	var occupied := _hud_areas.duplicate()
	var crowd: Dictionary[Vector2i, bool] = {}
	var head_height := HEAD * canvas.y.length()
	for foot: Vector2 in _drawn.values():
		var screen_foot := canvas * foot
		if bounds.has_point(screen_foot):
			crowd[TalkLayout.cell_of(screen_foot - Vector2(0.0, head_height * 0.35))] = true
			crowd[TalkLayout.cell_of(screen_foot - Vector2(0.0, head_height * 0.7))] = true
	var order := bubbles.duplicate()
	order.sort_custom(_before)
	for bubble: Bubble in order:
		bubble.foot = _drawn.get(bubble.unit_id, bubble.foot)
		var at := canvas * (bubble.foot - Vector2(0.0, HEAD))
		var half_width := clampf(canvas.x.length() * 14.0, 9.0, 30.0)
		occupied.append(Rect2(at - Vector2(half_width, 0.0), Vector2(half_width * 2, head_height)))
	for bubble: Bubble in order:
		var anchor := canvas * (bubble.foot - Vector2(0.0, HEAD))
		if not bounds.has_point(anchor):
			continue
		var reserved := TalkLayout.place(
			anchor, bubble.size + Vector2(0.0, TAIL), bounds, occupied, crowd
		)
		if not reserved.has_area():
			continue
		_paint_bubble(bubble, reserved.position, anchor, canvas.affine_inverse(), occupied)
		occupied.append(reserved)
	draw_set_transform_matrix(Transform2D.IDENTITY)


static func _before(a: Bubble, b: Bubble) -> bool:
	if a.priority != b.priority:
		return a.priority > b.priority
	if a.born != b.born:
		return a.born > b.born
	return a.squad_id < b.squad_id


func _paint_bubble(
	bubble: Bubble, at: Vector2, anchor: Vector2, inverse: Transform2D, occupied: Array[Rect2]
) -> void:
	var font := ThemeDB.fallback_font
	var line_height := font.get_height(FONT_SIZE)
	var alpha := _alpha(bubble)
	var tint := Color(1, 1, 1, alpha)
	var box := Rect2(Vector2.ZERO, bubble.size)
	var body_end := at + bubble.size
	var tail_x := clampf(anchor.x - at.x, 13.0, bubble.size.x - 13.0)
	var edge := at + Vector2(tail_x, bubble.size.y)
	draw_set_transform_matrix(inverse * Transform2D(0.0, at))
	if (
		anchor.y >= body_end.y
		and anchor.y - body_end.y <= TAIL + 10.0
		and absf(anchor.x - edge.x) <= 12.0
	):
		draw_texture_rect(
			_tails[bubble.style],
			Rect2(Vector2(tail_x - 10.0, bubble.size.y - 2.0), Vector2(20, 14)),
			false,
			tint
		)
	else:
		_draw_pointer(at, body_end, anchor, occupied, alpha)
	_bodies[bubble.style].modulate_color = tint
	draw_style_box(_bodies[bubble.style], box)
	var color := TEXT_LIGHT if STYLES[bubble.style] == "threat" else TEXT_DARK
	color.a = alpha
	for i in bubble.lines.size():
		draw_string(
			font,
			MARGIN + Vector2(0.0, line_height * i + font.get_ascent(FONT_SIZE)),
			bubble.lines[i],
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			FONT_SIZE,
			color
		)


func _draw_pointer(
	at: Vector2, body_end: Vector2, anchor: Vector2, occupied: Array[Rect2], alpha: float
) -> void:
	var from := anchor.clamp(at + Vector2.ONE * 4.0, body_end - Vector2.ONE * 4.0)
	var to := anchor - Vector2(0.0, 2.0)
	if TalkLayout.pointer_clear(from, to, occupied):
		draw_line(from - at, to - at, Color(0.15, 0.10, 0.06, alpha * 0.8), 2.5, true)
		draw_line(from - at, to - at, Color(0.89, 0.75, 0.47, alpha), 1.0, true)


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
