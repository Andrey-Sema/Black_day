class_name TownsfolkArt
extends RefCounted
## One townsman on the courtyard (TownsfolkLayer) or in the village (VillageLife). Twelve people,
## each in five colourways, baked in Blender (tools/art/bake_townsfolk.py) into sheets of one
## row per Pose and FRAMES columns: assets/art/units/townsfolk/townsfolk_<model>_<colour>.png.
## A walker's variant is model * COLOURWAYS + colour ([method pick]). What they carry (sack,
## bucket, basket) comes from townsfolk_loads.png. Without the sheets the figure is drawn by
## hand: a cast shadow, two legs, a tunic, arms, a head with an optional hood.

enum Pose { STAND, WALK, RUN, TALK, WORK, PRAY }

## The people, in the bake's order: craftsman, market woman, peasant, monk, stonemason, old
## man, burgher, maiden, baker, old woman, boy, woodsman.
const MODELS: int = 12
const COLOURWAYS: int = 5
const VARIANTS: int = MODELS * COLOURWAYS
const SHEET := "res://assets/art/units/townsfolk/townsfolk_%02d_%d.png"
const LOADS := "res://assets/art/units/townsfolk/townsfolk_loads.png"
## Sheet px (the bake's 44 x 54 game px cell at 3 px per game px); the foot 6 game px up.
const CELL := Vector2(132.0, 162.0)
const FOOT := Vector2(66.0, 144.0)
const FRAMES: int = 8
const SCALE: float = 1.0 / 3.0
## Leg cycle frames per unit of Walker.step (step grows .32 per px walked): a walking person
## covers ~15 px a stride pair, a running one ~22, so the feet do not slide.
const WALK_FRAMES: float = 1.7
const RUN_FRAMES: float = 1.1
const IDLE_FPS: float = 6.0
## Who works the quarry yard: craftsman, peasant, stonemason, woodsman.
const WORKERS: Array[int] = [0, 2, 4, 11]
## How often each person is met about the town (by model); the monk is rarer.
const MEETS: Array[int] = [3, 3, 3, 1, 2, 2, 2, 3, 2, 2, 2, 2]
## Height of each person's head above the foot (game px): where a basket sits, how high the
## sack is slung.
const TOP: Array[float] = [36.5, 36.5, 38.0, 36.0, 37.0, 35.0, 37.5, 36.5, 39.0, 34.5, 28.0, 36.5]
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
	var sheet := painted(person.variant)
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


## A person for a new walker: [param worker] for the quarry crew (a trade with a tool),
## anyone else by how often they are met; then one of their colourways.
static func pick(dice: RandomNumberGenerator, worker: bool) -> int:
	var model := WORKERS[dice.randi() % WORKERS.size()]
	if not worker:
		var total := 0
		for meets in MEETS:
			total += meets
		var roll := dice.randi() % total
		model = 0
		while roll >= MEETS[model]:
			roll -= MEETS[model]
			model += 1
	return model * COLOURWAYS + dice.randi() % COLOURWAYS


## The painted sheet of [param variant], or null while there is none.
static func painted(variant: int) -> Texture2D:
	var key := posmod(variant, VARIANTS)
	if not _sheets.has(key):
		var path := SHEET % [key / COLOURWAYS, key % COLOURWAYS]
		_sheets[key] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _sheets[key]


static func _loads() -> Texture2D:
	if not _sheets.has(-1):
		_sheets[-1] = load(LOADS) as Texture2D if ResourceLoader.exists(LOADS) else null
	return _sheets[-1]


static func _painted(
	canvas: Node2D,
	sheet: Texture2D,
	foot: Vector2,
	facing: float,
	step: float,
	pose: int,
	person: TownsfolkLayer.Walker
) -> void:
	var clock := person.clock * IDLE_FPS
	if pose == Pose.WALK:
		clock = step * WALK_FRAMES
	elif pose == Pose.RUN:
		clock = step * RUN_FRAMES
	var frame := int(clock) % FRAMES
	canvas.draw_set_transform(foot, 0.0, Vector2(1.0, 0.3))
	canvas.draw_circle(Vector2(1.5, 0.0), 7.0, Color(0.1, 0.1, 0.08, 0.26))
	var top := TOP[posmod(person.variant, VARIANTS) / COLOURWAYS] / SCALE
	var loads := _loads() if person.load > 0 else null
	canvas.draw_set_transform(foot, 0.0, Vector2(facing * SCALE, SCALE))
	if loads != null and person.load == 1:
		# The sack is slung over the far shoulder: behind the figure.
		_carry(canvas, loads, 0, Vector2(-10.0, -top * 0.58))
	canvas.draw_texture_rect_region(
		sheet, Rect2(-FOOT, CELL), Rect2(Vector2(frame, pose) * CELL, CELL)
	)
	if loads != null and person.load == 2:
		_carry(canvas, loads, 1, Vector2(13.0, -top * 0.2))
	elif loads != null and person.load == 3:
		_carry(canvas, loads, 2, Vector2(2.0, -top * 0.94))
	canvas.draw_set_transform(Vector2.ZERO)


## Draws load [param cell] of the loads sheet with its foot at [param at] (sheet px).
static func _carry(canvas: Node2D, loads: Texture2D, cell: int, at: Vector2) -> void:
	canvas.draw_texture_rect_region(
		loads, Rect2(at - FOOT, CELL), Rect2(Vector2(cell, 0) * CELL, CELL)
	)
