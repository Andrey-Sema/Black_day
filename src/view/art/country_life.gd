class_name CountryLife
extends Node2D
## What moves in the countryside: chimney and foundry smoke, mill sails, beacon and camp
## fires, boats rocking at their moorings, herds grazing and birds circling their roosts.
## A click on the countryside (poke) scatters the animals and puts the birds to flight. Pure
## view on the battle's clock (it stops when the battle pauses), no randomness beyond hashes,
## nothing read back by the battle.

const SAILS := preload("res://assets/art/terrain/landscape/mill_sails.png")
const SAIL_SPAN: float = 150.0
const SAIL_SPEED: float = TAU / 12.0
## Animals and birds within this distance of a click take fright (projected px).
const FRIGHT_RADIUS: float = 170.0
const FRIGHT_SECONDS: float = 3.2
const BIRDS_PER_FLOCK: int = 9
## Herd animals by kind (Plan.herds z): kit sheet, prop and the size it is drawn at.
const HERD_KINDS: Array[Array] = [
	["small", "sheep", 1.0], ["small", "cow", 1.0], ["props", "horse", 1.5], ["props", "goat", 1.5]
]
## How far past the screen's edge something is still drawn (projected px): the smoke rises and
## the birds circle well above their own point.
const SEEN_MARGIN: float = 180.0
const FLAMES: Array[Color] = [
	Color(1.0, 0.42, 0.12, 0.85), Color(1.0, 0.7, 0.25, 0.8), Color(1.0, 0.92, 0.6)
]

var seconds: float = 0.0
var _plan: CountrysideLayout.Plan
## Per animal: where it ran to from its grazing spot, and when the fright fades.
var _flight: PackedVector2Array = []
var _calm_at: PackedFloat32Array = []
## Per roost: when its flock was last scattered.
var _scattered: PackedFloat32Array = []
var _glow := _radial()
## The part of the countryside on screen when it was last drawn (0.26.0: only that is drawn).
var _view := Rect2()
## Redrawn at most RedrawPace.MAX_RATE times a second, and only when the clock or the view has
## changed since the last drawing.
var _pace := RedrawPace.new()
var _stale: bool = true


func take(plan: CountrysideLayout.Plan) -> void:
	_plan = plan
	var herds := plan.herds.size() if plan != null else 0
	var roosts := _roosts().size()
	_flight.resize(herds)
	_flight.fill(Vector2.ZERO)
	_calm_at.resize(herds)
	_calm_at.fill(-99.0)
	_scattered.resize(roosts)
	_scattered.fill(-99.0)
	queue_redraw()


## Moves the countryside on to the battle's [param at] (seconds) and redraws it if it changed
## and it is time (real [param now_usec]), or at once if the view moved past the last drawing.
## Returns whether it redraws.
func set_clock(at: float, now_usec: int = -1) -> bool:
	if _plan == null:
		return false
	if not is_equal_approx(at, seconds):
		seconds = at
		_stale = true
	var screen := _screen()
	_stale = _stale or screen.grow(SEEN_MARGIN) != _view
	var now := Time.get_ticks_usec() if now_usec < 0 else now_usec
	if not _stale or not _pace.due(now, not _view.encloses(screen)):
		return false
	_stale = false
	queue_redraw()
	return true


## A click on the countryside at [param point] (projected px). Returns whether anything there
## took fright (the caller plays a sound).
func poke(point: Vector2) -> bool:
	if _plan == null:
		return false
	var startled := false
	for i in _plan.herds.size():
		var at := _animal_at(i)
		var away := at - point
		if away.length() < FRIGHT_RADIUS:
			_flight[i] = away.normalized() * (110.0 - away.length() * 0.35)
			_calm_at[i] = seconds + FRIGHT_SECONDS
			startled = true
	var roosts := _roosts()
	for i in roosts.size():
		if roosts[i].distance_to(point) < FRIGHT_RADIUS * 1.6:
			_scattered[i] = seconds
			startled = true
	_stale = _stale or startled
	return startled


## The part of the countryside on screen (projected px), from the canvas this node is drawn on;
## everything when there is no viewport (tests).
func _screen() -> Rect2:
	var viewport := get_viewport() if is_inside_tree() else null
	if viewport == null:
		return Rect2(-1.0e6, -1.0e6, 2.0e6, 2.0e6)
	var screen := Rect2(Vector2.ZERO, viewport.get_visible_rect().size)
	return get_global_transform_with_canvas().affine_inverse() * screen


## The part drawn: the screen and a margin for the smoke and the birds above their points.
func _seen() -> Rect2:
	return _screen().grow(SEEN_MARGIN)


func _draw() -> void:
	if _plan == null:
		return
	_view = _seen()
	var tick := seconds * SimWorld.TICK_RATE
	for item in _plan.items:
		if item.life.is_empty() or not _view.has_point(item.foot):
			continue
		match item.life:
			"smoke":
				var heavy := 1.6 if item.anchor.y < -70.0 else 0.85
				CitadelCourt.paint_chimney_smoke(self, item.foot + item.anchor, tick, heavy)
			"sails":
				_sails(item)
			"fire":
				_fire(item.foot + item.anchor, item.size, hash(item.foot))
			"blaze":  # a plundered cottage (CountrysideVillage): flames in the roof, black smoke
				var roof := item.foot + item.anchor
				CitadelCourt.paint_chimney_smoke(self, roof + Vector2(0.0, -10.0), tick, 2.2)
				_fire(roof, item.size * 2.0, hash(item.foot))
				_fire(roof + Vector2(-22.0, 6.0) * item.size, item.size * 1.4, hash(item.foot) + 7)
			"glow":
				var pulse := 0.55 + 0.25 * sin(seconds * 3.1) + 0.12 * sin(seconds * 7.7)
				var spot := item.foot + item.anchor
				_light(spot, 46.0, Color(1.0, 0.55, 0.2, 0.32 * pulse))
			"bob":
				_boat(item)
	_herds()
	_birds()


func _sails(item: CountrysideLayout.Item) -> void:
	var axle := item.foot + item.anchor
	var turn := fposmod(0.35 + seconds * SAIL_SPEED + item.foot.x * 0.01, TAU)
	var span := SAIL_SPAN * item.size / CountrysideSets.BUILDING_SIZE
	var size := SAILS.get_size() * (span / SAILS.get_width())
	var frame := Transform2D(0.0, Vector2(1.0, BattleSpace.HEIGHT), 0.0, axle)
	draw_set_transform_matrix(frame * Transform2D(turn, Vector2.ZERO))
	draw_texture_rect(SAILS, Rect2(-size * 0.5, size), false, Color(0.86, 0.84, 0.8))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _fire(at: Vector2, size: float, seed: int) -> void:
	var phase := float(seed % 997) * 0.37
	var flicker := 0.8 + 0.2 * sin(seconds * 9.0 + phase) * sin(seconds * 5.3 + phase * 2.0)
	_light(at, 60.0 * size, Color(1.0, 0.58, 0.22, 0.22 * flicker))
	for i in 3:
		var lick := sin(seconds * (7.0 + i * 2.3) + phase + i) * 2.0
		var height := (11.0 - i * 2.5) * flicker * size
		var flame := Rect2(at + Vector2(lick - 4.0 * size, -height), Vector2(8.0 * size, height))
		draw_texture_rect(_glow, flame, false, FLAMES[i])
	for i in 4:
		var age := fposmod(seconds * 0.7 + i * 0.25 + phase, 1.0)
		var spark := at + Vector2(sin(age * 9.0 + i) * 6.0, -14.0 - age * 40.0) * size
		draw_circle(spark, 1.1, Color(1.0, 0.75, 0.35, 1.0 - age))


func _light(at: Vector2, radius: float, color: Color) -> void:
	var box := Rect2(at - Vector2(radius, radius * 0.6), Vector2(radius * 2.0, radius * 1.2))
	draw_texture_rect(_glow, box, false, color)


func _boat(item: CountrysideLayout.Item) -> void:
	var phase := float(hash(item.foot) % 628) * 0.01
	var rise := sin(seconds * 1.3 + phase) * 1.6
	var roll := sin(seconds * 0.9 + phase) * 0.025
	var entry := EnvironmentKit.sheet(item.sheet)
	if entry == null:
		return
	var ripple := Rect2(item.foot - Vector2(48, 7) * item.size, Vector2(96, 14) * item.size)
	draw_texture_rect(_glow, ripple, false, Color(0.75, 0.85, 0.85, 0.12 + 0.05 * sin(seconds)))
	draw_set_transform(item.foot + Vector2(0, rise), roll)
	EnvironmentKit.stamp(self, entry, item.cell, Vector2.ZERO, item.size, item.tint)
	draw_set_transform(Vector2.ZERO)


func _herds() -> void:
	# Where each animal on screen stands, worked out once (the sort used to redo it per compare).
	var order: Array[int] = []
	var spots: Dictionary[int, Vector2] = {}
	for i in _plan.herds.size():
		var spot := _animal_at(i)
		if _view.has_point(spot):
			order.append(i)
			spots[i] = spot
	order.sort_custom(func(a: int, b: int) -> bool: return spots[a].y < spots[b].y)
	for i in order:
		var kind: Array = HERD_KINDS[clampi(roundi(_plan.herds[i].z), 0, HERD_KINDS.size() - 1)]
		var cells := EnvironmentKit.cells(str(kind[0]), str(kind[1]))
		var entry := EnvironmentKit.sheet(str(kind[0]))
		if cells.is_empty() or entry == null:
			continue
		var hop := 0.0
		if seconds < _calm_at[i]:
			hop = absf(sin(seconds * 14.0 + i)) * 3.0
		var size := DataConvert.to_float(kind[2])
		EnvironmentKit.stamp(self, entry, cells[0], spots[i] - Vector2(0, hop), size)


## Where animal [param i] stands now: it ambles round its grazing spot and, after a fright,
## bolts away and wanders slowly back.
func _animal_at(i: int) -> Vector2:
	var home := Vector2(_plan.herds[i].x, _plan.herds[i].y)
	var phase := float(i) * 1.913
	var amble := Vector2(
		sin(seconds * 0.11 + phase) * 22.0, sin(seconds * 0.07 + phase * 1.7) * 9.0
	)
	var elapsed := 1.0 - clampf((_calm_at[i] - seconds) / FRIGHT_SECONDS, 0.0, 1.0)
	var run := smoothstep(0.0, 0.22, elapsed) * (1.0 - smoothstep(0.4, 1.0, elapsed))
	return home + amble + _flight[i] * run


func _roosts() -> PackedVector2Array:
	if _plan == null:
		return PackedVector2Array()
	return _plan.roosts


func _birds() -> void:
	var roosts := _roosts()
	for r in roosts.size():
		if not _view.has_point(roosts[r]):
			continue
		var since := seconds - _scattered[r]
		var alarm := clampf(1.0 - since / 9.0, 0.0, 1.0) if since >= 0.0 else 0.0
		for b in BIRDS_PER_FLOCK:
			var phase := float(b) * TAU / BIRDS_PER_FLOCK + r * 0.7
			var speed := 0.55 + 0.08 * (b % 3) + alarm * 0.9
			var radius := 34.0 + 10.0 * (b % 4) + alarm * 140.0
			var angle := seconds * speed + phase
			var lift := 30.0 + 8.0 * sin(seconds * 0.8 + b) + alarm * 90.0
			var at := roosts[r] + Vector2(cos(angle) * radius, sin(angle) * radius * 0.4 - lift)
			var flap := sin(seconds * (9.0 + alarm * 8.0) + b * 1.3)
			var tip := -2.6 * flap
			draw_polyline(
				PackedVector2Array([at + Vector2(-4.2, tip), at, at + Vector2(4.2, tip)]),
				Color(0.08, 0.08, 0.09, 0.85),
				1.3
			)


static func _radial() -> GradientTexture2D:
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var stamp := GradientTexture2D.new()
	stamp.gradient = fade
	stamp.width = 32
	stamp.height = 32
	stamp.fill = GradientTexture2D.FILL_RADIAL
	stamp.fill_from = Vector2(0.5, 0.5)
	stamp.fill_to = Vector2(1.0, 0.5)
	return stamp
