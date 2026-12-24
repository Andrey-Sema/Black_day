class_name SmokeArt
extends RefCounted
## Smoke of ragged puffs (assets/art/vfx/fx_smoke_puffs.png) instead of round blots: the thin
## thread over a chimney and the dark reek of a building beaten to its worst stage. Both are
## CanvasLoops, so over the retained fortress they cost nothing until its state changes.

const PUFFS := preload("res://assets/art/vfx/fx_smoke_puffs.png")
const CELL: float = 64.0
const SHAPES: int = 8
## A chimney's puffs rise for 150 ticks, a pose every three.
const CHIMNEY_PERIOD: float = 150.0
const CHIMNEY_FRAMES: int = 50
const CHIMNEY_PUFFS: int = 8
const CHIMNEY_TINT := Color(0.86, 0.84, 0.79)
## The reek climbs slower and thicker.
const REEK_PERIOD: float = 132.0
const REEK_FRAMES: int = 44
const REEK_PUFFS: int = 9
const REEK_TINT := Color(0.17, 0.155, 0.15)
## Where a burnt-out building still smoulders, as shares of its picture from the top left.
const SEATS: Array[Vector2] = [Vector2(0.36, 0.44), Vector2(0.66, 0.58), Vector2(0.5, 0.72)]
const EMBER := Color(1.0, 0.45, 0.16)


static func chimney(canvas: Node2D, at: Vector2, tick: float, size := 1.0) -> void:
	var pose := func(time: float) -> void: _thread(canvas, at, time, size)
	CanvasLoop.paint(canvas, tick, CHIMNEY_PERIOD, CHIMNEY_FRAMES, pose)


## A building nearly down ([param ruin] false) or fallen: dark smoke from inside its walls and
## embers under it, no open flames. [param body]: its picture on the canvas.
static func smoulder(canvas: Node2D, body: Rect2, tick: float, ruin := false) -> void:
	var pose := func(time: float) -> void: _reek(canvas, body, time, ruin)
	CanvasLoop.paint(canvas, tick, REEK_PERIOD, REEK_FRAMES, pose)


static func _thread(canvas: Node2D, at: Vector2, tick: float, size: float) -> void:
	for i in CHIMNEY_PUFFS:
		var odd := _odd(i)
		var age := fposmod((tick / CHIMNEY_PERIOD) + (i + 0.55 * odd) / CHIMNEY_PUFFS, 1.0)
		var sway := sin(age * 6.0 + odd * 9.0) * (1.0 + 6.0 * age) * (0.4 + 0.6 * odd)
		var drift := Vector2(34.0 * pow(age, 1.7) + sway, -66.0 * pow(age, 0.82))
		var span := (6.0 + (23.0 + 10.0 * odd) * pow(age, 0.8)) * size
		var fade := smoothstep(0.0, 0.08, age) * pow(1.0 - age, 1.5)
		var alpha := fade * (0.52 + 0.24 * odd) * minf(size, 1.2)
		_puff(canvas, at + drift * size, span, i, Color(CHIMNEY_TINT, alpha))


static func _reek(canvas: Node2D, body: Rect2, tick: float, ruin: bool) -> void:
	var size := clampf(body.size.x / 105.0, 0.75, 1.7)
	var seats := 1 if ruin else SEATS.size() - 1
	for seat in seats:
		var share := SEATS[SEATS.size() - 1] if ruin else SEATS[seat]
		var from := body.position + body.size * share
		_embers(canvas, from, tick, size, seat)
		for i in REEK_PUFFS:
			var odd := _odd(i + seat * 13)
			var age := fposmod(tick / REEK_PERIOD + (i + 0.6 * odd) / REEK_PUFFS + seat * 0.37, 1.0)
			var roll := sin(age * 5.0 + odd * 11.0) * (2.0 + 7.0 * age)
			var drift := Vector2(30.0 * pow(age, 1.5) + roll, -96.0 * pow(age, 0.88))
			var span := (18.0 + (46.0 + 16.0 * odd) * pow(age, 0.75)) * size
			var fade := smoothstep(0.0, 0.14, age) * pow(1.0 - age, 0.85)
			var alpha := fade * (0.7 if ruin else 1.0) * (0.75 + 0.25 * odd)
			var tint := REEK_TINT.lerp(CHIMNEY_TINT, (0.1 + 0.3 * odd) * (1.0 + age))
			_puff(canvas, from + drift * size, span, i + seat * 3, Color(tint, alpha))


## Glowing spots breathing under the smoke.
static func _embers(canvas: Node2D, at: Vector2, tick: float, size: float, seat: int) -> void:
	for i in 4:
		var odd := _odd(i * 7 + seat * 5)
		var off := Vector2((i - 1.5) * 5.0 + odd * 3.0, 2.0 + 3.0 * _odd(i + 21)) * size
		var glow := 0.5 + 0.5 * sin(tick * TAU / REEK_PERIOD * (3 + i % 3) + odd * 6.0)
		var span := Vector2(4.6, 3.2) * size
		var warm := Color(EMBER, 0.20 + 0.34 * glow)
		canvas.draw_texture_rect_region(PUFFS, Rect2(at + off - span * 0.5, span), _cell(i), warm)


static func _puff(canvas: Node2D, at: Vector2, span: float, shape: int, tint: Color) -> void:
	var size := Vector2(span, span)
	canvas.draw_texture_rect_region(PUFFS, Rect2(at - size * 0.5, size), _cell(shape), tint)


static func _cell(shape: int) -> Rect2:
	return Rect2((shape % SHAPES) * CELL, 0.0, CELL, CELL)


## A fixed 0..1 for each puff: its size, sway and place in the row differ from its neighbours'.
static func _odd(i: int) -> float:
	return fposmod((i + 1) * 0.618034, 1.0)
