class_name StructureDebris
extends Node2D
## Local fragments as atlas stamps (FieldDrift), paced by RedrawPace, with separate cached
## ground marks. Only collect() can read the world. Frame redraws use copied visual poses.

enum Look { CHIPS, FRACTURE, DUST }
enum Level { OFF, NORMAL, HIGH }

const ATLAS := preload("res://assets/art/vfx/structure_debris.svg")
const CHIP_CELL: float = 24.0
const DUST_CELL := Rect2(96.0, 0.0, 48.0, 48.0)
const MARK_CELL := Vector2(64.0, 48.0)
const MAX_CHIPS: int = 64
const HIGH_MAX_CHIPS: int = 112
const MAX_BURSTS_PER_TICK: int = 4
const MAX_MARKS: int = 96
const REACH: float = 164.0
const HIGH_REACH: float = 200.0
const LAND_LIMIT: float = 71.0
const SPREAD: float = 1.12
const HIGH_SPREAD: float = 1.34
const HIGH_LAND_LIMIT: float = 96.0
const MAX_AGE: float = 0.82
const MARK_SIZE := Vector2(55.0, 39.0)
const HIGH_MARK_SIZE := Vector2(79.0, 50.0)


class Chip:
	var start: Vector2
	var stop: Vector2
	var birth: float
	var span: float
	var bounce: float
	var size: float
	var row: int
	var phase: int
	var turn: float
	var tone: float

	func point(age: float) -> Vector2:
		var t := clampf(age / span, 0.0, 1.0)
		return start.lerp(stop, t) - Vector2(0.0, 4.0 * bounce * t * (1.0 - t))


class Mark:
	var at: Vector2
	var surface: StructureDamageWatch.Surface
	var strength: float


var look: Look = Look.FRACTURE
var level: int = Level.NORMAL
var _watch := StructureDamageWatch.new()
var _chips: Array[Chip] = []
var _marks: Dictionary[int, Mark] = {}
var _ground := Node2D.new()
var _pace := RedrawPace.new()
var _clock: float = 0.0
var _area := Rect2()
var _last_draw := Rect2()
var _marked: bool = false
var _drawn: bool = false
var _dirty: bool = false


func _init() -> void:
	add_child(_ground)


func _ready() -> void:
	name = "StructureDebris"
	set_pilot(OS.get_cmdline_user_args())
	z_as_relative = false
	z_index = 2
	_ground.name = "GroundDamageTraces"
	_ground.z_as_relative = false
	_ground.z_index = -1
	_ground.draw.connect(_paint_ground)


## Art comparison launch flags only; regular production uses the middle profile.
func set_pilot(arguments: PackedStringArray) -> void:
	if not OS.is_debug_build():
		return
	for arg in arguments:
		match arg:
			"--debris-style=chips":
				look = Look.CHIPS
			"--debris-style=fracture":
				look = Look.FRACTURE
			"--debris-style=dust":
				look = Look.DUST


## Graphics preference only. Off discards decorative traces and stops scanning HP;
## the first published world after re-enable establishes a fresh baseline.
func set_level(value: int) -> void:
	var next := clampi(value, Level.OFF, Level.HIGH)
	if next == level:
		return
	level = next
	if level == Level.OFF:
		reset()
		return
	# Switch presentation in place, keeping local ground anchors. Airborne chips
	# from the former quality are short-lived and must not overflow the new cap.
	_chips.clear()
	_pace.reset()
	_drawn = false
	_dirty = false
	_last_draw = Rect2()
	queue_redraw()
	_ground.queue_redraw()


func chip_cap() -> int:
	return HIGH_MAX_CHIPS if level == Level.HIGH else MAX_CHIPS


func reach() -> float:
	return HIGH_REACH if level == Level.HIGH else REACH


func reset() -> void:
	_watch.reset()
	_clear()


func _clear() -> void:
	_chips.clear()
	_marks.clear()
	_clock = 0.0
	_pace.reset()
	_last_draw = Rect2()
	queue_redraw()
	_ground.queue_redraw()
	_marked = false
	_drawn = false
	_dirty = false


func collect(world: SimWorld, shown: Rect2) -> void:
	if level == Level.OFF:
		return
	if _watch.collect(world):
		_clear()
	_area = shown.grow(reach())
	if _watch.hits.is_empty():
		return
	var emitted := 0
	# A collapse wins a pulse slot over little chips from simultaneous impacts.
	for collapsed: bool in [true, false]:
		for hit in _watch.hits:
			if hit.collapsed != collapsed:
				continue
			var nearby := not shown.has_area() or _area.has_point(hit.foot)
			_trace(hit)
			if nearby and emitted < MAX_BURSTS_PER_TICK and _chips.size() < chip_cap():
				_add_chips(hit)
				emitted += 1
	if _marked:
		_ground.queue_redraw()
		_marked = false


## Animation can advance while the worker owns the world. Pausing only permits newly
## exposed edges to redraw; a settled ground trace never needs a per-frame update.
func advance(seconds: float, paused: bool, shown: Rect2) -> void:
	if level == Level.OFF:
		return
	_area = shown.grow(reach())
	if _chips.is_empty() and not _drawn:
		return
	if paused and not _dirty and _last_draw.encloses(shown):
		return
	if not paused:
		_clock += seconds
		var tail := _chips.size() - 1
		while tail >= 0:
			if _clock - _chips[tail].birth >= _chips[tail].span:
				_chips.remove_at(tail)
			tail -= 1
	if _chips.is_empty():
		queue_redraw()
		_drawn = false
		_pace.reset()
	elif _pace.due(Time.get_ticks_usec(), _dirty or not _last_draw.encloses(shown)):
		queue_redraw()
		_drawn = true


func _add_chips(hit: StructureDamageWatch.Hit) -> void:
	if level == Level.OFF:
		return
	_dirty = true
	var count := mini(chip_cap() - _chips.size(), count_for(look, hit.force, hit.collapsed, level))
	for i in count:
		_chips.append(chip_for(hit, look, i, _clock, level))
	if look == Look.DUST and _chips.size() < chip_cap():
		_chips.append(dust_for(hit, _clock))


static func count_for(
	preset: Look, force: float, collapsed: bool, quality: int = Level.NORMAL
) -> int:
	if quality == Level.OFF:
		return 0
	var count := 4 + roundi(3.0 * force) + (2 if collapsed else 0)
	var normal := (
		count - 1 if preset == Look.CHIPS else (count + 2 if preset == Look.FRACTURE else count)
	)
	return roundi(float(normal) * 1.5) if quality == Level.HIGH else normal


static func chip_for(
	hit: StructureDamageWatch.Hit,
	preset: Look,
	index: int,
	birth: float,
	quality: int = Level.NORMAL
) -> Chip:
	var side := _sample(hit.seed, index, 0)
	var weight := _sample(hit.seed, index, 1)
	var spin := _sample(hit.seed, index, 2)
	var sweep := 0.72 if preset == Look.CHIPS else (1.0 if preset == Look.FRACTURE else 0.86)
	var forward := (14.0 + 28.0 * weight + 6.0 * hit.force) * sweep * SPREAD
	var lateral := (side - 0.5) * 55.0 * sweep * SPREAD
	var drift := (hit.away * forward + hit.away.orthogonal() * lateral).limit_length(LAND_LIMIT)
	var chip := Chip.new()
	chip.birth = birth
	chip.stop = hit.foot + drift
	chip.start = (
		hit.foot
		+ hit.away * 3.0
		+ hit.away.orthogonal() * (side - 0.5) * 30.0
		- Vector2(0.0, hit.height * (0.8 + 0.16 * spin))
	)
	chip.span = 0.42 + 0.25 * weight + (0.07 if hit.collapsed else 0.0)
	chip.bounce = (7.0 + 17.0 * spin) * SPREAD
	chip.size = (7.0 + 7.0 * weight + 2.0 * hit.force) * (0.87 if preset == Look.CHIPS else 1.0)
	chip.phase = floori(side * 4.0)
	chip.turn = (5.0 + spin * 5.0) * (-1.0 if side < 0.5 else 1.0)
	chip.tone = 0.87 + _sample(hit.seed, index, 3) * 0.2
	chip.row = fragment_row(hit.surface, index)
	if quality == Level.HIGH:
		chip.stop = hit.foot + (drift * HIGH_SPREAD).limit_length(HIGH_LAND_LIMIT)
		chip.bounce *= HIGH_SPREAD
		chip.span *= 1.16
		# Several larger pieces stand out, not just a larger number of tiny pixels.
		chip.size *= 1.52 if index % 4 == 0 else 1.24
		chip.turn *= 1.16
	return chip


static func dust_for(hit: StructureDamageWatch.Hit, birth: float) -> Chip:
	var puff := Chip.new()
	puff.start = hit.foot - Vector2(0.0, hit.height * 0.72)
	puff.stop = hit.foot + hit.away * 21.0 * SPREAD
	puff.birth = birth
	puff.span = MAX_AGE
	puff.size = 30.0 + 13.0 * hit.force
	puff.bounce = 11.0
	puff.row = -1
	return puff


static func fragment_row(surface: StructureDamageWatch.Surface, index: int) -> int:
	# Both members of a mix occur in the first two particles, even when the global
	# pool truncates the burst; never introduce unrelated material for variation.
	match surface:
		StructureDamageWatch.Surface.STONE_TIMBER:
			return [0, 1, 0, 1, 0][index % 5]
		StructureDamageWatch.Surface.TIMBER_GLASS:
			return [1, 2, 1, 1, 2][index % 5]
		StructureDamageWatch.Surface.STONE_GLASS:
			return [0, 2, 0, 2, 0][index % 5]
		StructureDamageWatch.Surface.TIMBER:
			return 1
		_:
			return 0


static func _sample(seed: int, index: int, salt: int) -> float:
	return float(hash(Vector3i(seed, index, salt)) & 65535) / 65536.0


func _trace(hit: StructureDamageWatch.Hit) -> void:
	if level == Level.OFF:
		return
	var mark: Mark = _marks.get(hit.key)
	if mark == null:
		if _marks.size() >= MAX_MARKS:
			# Oldest impact gets evicted; visible ruins still have rubble in their base art.
			_marks.erase(_marks.keys()[0])
		mark = Mark.new()
		mark.at = hit.foot + hit.away * 28.0 * SPREAD
		mark.surface = hit.surface
		mark.strength = 0.0
		_marks[hit.key] = mark
	var strength := 1.0 if hit.collapsed else minf(0.86, mark.strength + 0.3 + hit.force * 0.3)
	if strength > mark.strength:
		mark.strength = strength
		_marked = true


func _draw() -> void:
	_dirty = false
	_last_draw = _area
	for chip in _chips:
		var age := _clock - chip.birth
		var point := chip.point(age)
		if _area.has_area() and not _area.has_point(point):
			continue
		paint_chip(self, chip, point, age)


static func chip_source(chip: Chip, age: float) -> Rect2:
	if chip.row < 0:
		return DUST_CELL
	var turn := posmod(chip.phase + floori(age * chip.turn), 4)
	return Rect2(turn * CHIP_CELL, chip.row * CHIP_CELL, CHIP_CELL, CHIP_CELL)


static func chip_bounds(chip: Chip, point: Vector2, age: float) -> Rect2:
	var t := clampf(age / chip.span, 0.0, 1.0)
	var size := chip.size * (1.0 + 0.85 * t if chip.row < 0 else 1.0)
	return Rect2(point - Vector2.ONE * size * 0.5, Vector2.ONE * size)


static func chip_tint(chip: Chip, age: float) -> Color:
	var t := clampf(age / chip.span, 0.0, 1.0)
	var fade := 1.0 - smoothstep(0.68, 1.0, t)
	var alpha := fade * (0.57 * sin(t * PI) if chip.row < 0 else 1.0)
	return Color(chip.tone, chip.tone, chip.tone, alpha)


static func paint_chip(canvas: Node2D, chip: Chip, point: Vector2, age: float) -> void:
	canvas.draw_texture_rect_region(
		ATLAS, chip_bounds(chip, point, age), chip_source(chip, age), chip_tint(chip, age)
	)


static func mark_box(at: Vector2, strength: float, quality: int = Level.NORMAL) -> Rect2:
	var base := HIGH_MARK_SIZE if quality == Level.HIGH else MARK_SIZE
	var size := base * lerpf(0.84, 1.28, strength)
	return Rect2(at - size * 0.5, size)


static func mark_source(
	surface: StructureDamageWatch.Surface, quality: int = Level.NORMAL
) -> Rect2:
	var top := 192.0 if quality == Level.HIGH else 96.0
	return Rect2(
		Vector2(surface % 3 * MARK_CELL.x, top + floorf(float(surface) / 3.0) * MARK_CELL.y),
		MARK_CELL
	)


static func mark_tint(strength: float) -> Color:
	return Color(1.0, 1.0, 1.0, 0.47 + strength * 0.47)


func _paint_ground() -> void:
	for mark: Mark in _marks.values():
		_ground.draw_texture_rect_region(
			ATLAS,
			mark_box(mark.at, mark.strength, level),
			mark_source(mark.surface, level),
			mark_tint(mark.strength)
		)
