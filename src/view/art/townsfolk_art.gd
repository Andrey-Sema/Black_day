class_name TownsfolkArt
extends RefCounted
## One townsman on the courtyard (TownsfolkLayer). Until the painted sheet comes
## (docs/tasks/ART_TOWN_AND_MERCENARIES.md: assets/art/units/townsfolk/townsfolk_<n>.png, rows by
## Pose, FRAMES columns of CELL px, foot at FOOT) the figure is drawn by hand: a cast shadow,
## two legs, a tunic, arms, a head with an optional hood, and what it carries.

enum Pose { STAND, WALK, RUN, TALK, WORK, PRAY }

const SHEET := "res://assets/art/units/townsfolk/townsfolk_%d.png"
const VARIANTS: int = 6
const CELL := Vector2(96.0, 128.0)
const FOOT := Vector2(48.0, 120.0)
const FRAMES: int = 8
## Painted cells are drawn at this scale (a 128 px cell ~ a 40 px figure, beside 46 px soldiers).
const SCALE: float = 0.31
const INK := Color("241d17")

static var _sheets: Dictionary[int, Texture2D] = {}


static func figure(
	canvas: Node2D,
	foot: Vector2,
	facing: float,
	step: float,
	pose: int,
	person: TownsfolkLayer.Walker
) -> void:
	var sheet := painted(person.variant % VARIANTS)
	if sheet != null:
		_painted(canvas, sheet, foot, facing, step, pose, person)
		return
	var height := TownsfolkLayer.FIGURE_HEIGHT
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.3))
	canvas.draw_circle(Vector2(2.0, 0.0), 9.0, Color(0.1, 0.1, 0.08, 0.28))
	canvas.draw_set_transform(Vector2.ZERO)
	var moving := pose in [Pose.WALK, Pose.RUN]
	var swing := sin(step) * (5.0 if pose == Pose.RUN else 3.2) if moving else 0.0
	var lean := Vector2(facing * 2.5, 0.0) if pose == Pose.RUN else Vector2.ZERO
	var hip := foot + Vector2(0.0, -height * 0.42) + lean * 0.5
	var bob := absf(sin(step)) * (1.6 if pose == Pose.RUN else 0.8) if moving else 0.0
	hip.y -= bob
	var dark := person.clothes.darkened(0.35)
	canvas.draw_line(hip + Vector2(-2.0, 0.0), foot + Vector2(-2.0 + swing, 0.0), dark, 2.6)
	canvas.draw_line(hip + Vector2(2.0, 0.0), foot + Vector2(2.0 - swing, 0.0), dark, 2.6)
	var neck := hip + Vector2(0.0, -height * 0.36) + lean
	if pose == Pose.WORK:
		neck += Vector2(facing * 3.0, 3.0 + absf(sin(person.clock * 5.0)) * 2.0)
	var tunic := PackedVector2Array(
		[
			neck + Vector2(-4.0, 0.0),
			neck + Vector2(4.0, 0.0),
			hip + Vector2(6.5, 3.0),
			hip + Vector2(-6.5, 3.0)
		]
	)
	canvas.draw_colored_polygon(tunic, person.clothes)
	canvas.draw_polyline(tunic + PackedVector2Array([tunic[0]]), Color(INK, 0.55), 1.0)
	_arms(canvas, neck, hip, facing, swing, pose, person)
	var head := neck + Vector2(facing * 0.8, -4.6)
	canvas.draw_circle(head, 3.9, person.skin)
	if person.hood:
		canvas.draw_arc(head, 4.4, PI * 0.95, PI * 2.05, 8, person.clothes.darkened(0.15), 2.6)
	else:
		canvas.draw_arc(head, 4.0, PI * 1.05, PI * 1.95, 6, Color("4a3524"), 2.0)
	_load(canvas, head, neck, hip, facing, person.load)


static func _arms(
	canvas: Node2D,
	neck: Vector2,
	hip: Vector2,
	facing: float,
	swing: float,
	pose: int,
	person: TownsfolkLayer.Walker
) -> void:
	var shoulder := neck + Vector2(0.0, 2.0)
	var sleeve := person.clothes.darkened(0.12)
	var reach := hip.y - shoulder.y
	var front := shoulder + Vector2(facing * 3.0 - swing * 0.6, reach * 0.85)
	var back := shoulder + Vector2(-facing * 2.0 + swing * 0.6, reach * 0.85)
	match pose:
		Pose.TALK:
			var lift := 0.5 + 0.5 * sin(person.clock * 4.0)
			front = shoulder + Vector2(facing * 8.0, -2.0 - lift * 5.0)
		Pose.WORK:
			var blow := absf(sin(person.clock * 5.0))
			front = shoulder + Vector2(facing * (7.0 + blow * 3.0), -6.0 + blow * 14.0)
			back = front + Vector2(-facing * 2.0, 1.0)
			canvas.draw_line(front, front + Vector2(facing * 6.0, -5.0), Color("6d6a63"), 2.0)
		Pose.PRAY:
			front = shoulder + Vector2(facing * 4.0, 5.0)
			back = front
	canvas.draw_line(shoulder, back, sleeve, 2.2)
	canvas.draw_line(shoulder, front, sleeve, 2.2)
	canvas.draw_circle(front, 1.3, person.skin)


static func _load(
	canvas: Node2D, head: Vector2, neck: Vector2, hip: Vector2, facing: float, load: int
) -> void:
	match load:
		1:  # a sack over the shoulder
			canvas.draw_circle(neck + Vector2(-facing * 5.0, 3.0), 5.0, Color("b08d5b"))
			canvas.draw_arc(
				neck + Vector2(-facing * 5.0, 3.0), 5.0, 0.0, TAU, 10, Color(INK, 0.5), 1.0
			)
		2:  # a bucket in hand
			var bucket := Rect2(hip + Vector2(facing * 6.0 - 2.5, 1.0), Vector2(5.0, 5.0))
			canvas.draw_rect(bucket, Color("7d5b3b"))
			canvas.draw_rect(Rect2(bucket.position, Vector2(5.0, 1.4)), Color("8fb4c2"))
		3:  # a basket on the head
			var basket := Rect2(head + Vector2(-5.0, -8.0), Vector2(10.0, 4.5))
			canvas.draw_rect(basket, Color("a27b47"))
			canvas.draw_circle(basket.position + Vector2(3.0, 0.0), 1.8, Color("b6452f"))
			canvas.draw_circle(basket.position + Vector2(7.0, 0.0), 1.8, Color("9bb14a"))


## The painted sheet of [param variant], or null while there is none.
static func painted(variant: int) -> Texture2D:
	if not _sheets.has(variant):
		var path := SHEET % variant
		_sheets[variant] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _sheets[variant]


static func _painted(
	canvas: Node2D,
	sheet: Texture2D,
	foot: Vector2,
	facing: float,
	step: float,
	pose: int,
	person: TownsfolkLayer.Walker
) -> void:
	var moving := pose in [Pose.WALK, Pose.RUN]
	var clock := step if moving else person.clock * 6.0
	var frame := int(clock) % FRAMES
	var region := Rect2(Vector2(frame, pose) * CELL, CELL)
	var size := CELL * SCALE
	canvas.draw_set_transform(foot, 0.0, Vector2(facing, 1.0))
	canvas.draw_texture_rect_region(sheet, Rect2(-FOOT * SCALE, size), region)
	canvas.draw_set_transform(Vector2.ZERO)
