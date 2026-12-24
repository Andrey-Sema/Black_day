class_name CountryLife
extends Node2D
## What moves in the countryside: chimney and foundry smoke, mill sails, beacon and camp
## fires, boats rocking at their moorings, herds grazing and birds circling their roosts.
## A click on the countryside (poke) scatters the animals and puts the birds to flight, and
## troops coming near (watch, from FieldLife) send them running in two strides. Pure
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
	["small", "sheep", 1.0],
	["small", "cow", 1.0],
	["props", "horse", 1.5],
	["props", "goat", 1.5],
	["small", "dog_sit", 1.0],
	["small", "deer_graze", 1.0],
]
## The two strides an animal of each kind runs in (cells of its sheet); empty: it hops.
const RUN_STRIDES: Array[Array] = [
	["sheep_run", "sheep"], ["cow_run", "cow"], [], [], ["dog_a", "dog_b"], ["deer_a", "deer_b"]
]
## Strides a second while running.
const STRIDE_RATE: float = 7.0
## Troops nearer than this to an animal (projected px) send it running from them, at most once
## every FLEE_CHECK seconds; it runs FLEE_REACH px and takes FLEE_SECONDS to calm down.
const FLEE_RADIUS: float = 300.0
const FLEE_CHECK: float = 1.0
const FLEE_REACH: float = 170.0
const FLEE_SECONDS: float = 6.0
## How far past the screen's edge something is still drawn (projected px): the smoke rises and
## the birds circle well above their own point.
const SEEN_MARGIN: float = 180.0
## A circling bird's mark reaches less than this from its point (wings and stroke).
const BIRD_REACH: float = 8.0
const FLAMES: Array[Color] = [
	Color(1.0, 0.42, 0.12, 0.85), Color(1.0, 0.7, 0.25, 0.8), Color(1.0, 0.92, 0.6)
]


## A moving part of the countryside and what stays the same about it from drawing to drawing
## (0.26.2: worked out in take, not on each drawing; docs/performance/FRAME_GAP.md).
class Live:
	extends RefCounted
	var item: CountrysideLayout.Item
	## Where the part sits: the foot plus the anchor (smoke, fire, glow, sails).
	var spot := Vector2.ZERO
	## Smoke's weight, or a fire's flicker phase.
	var amount: float = 0.0
	## A blaze's second fire's flicker phase, or a boat's bob phase.
	var other: float = 0.0
	## A mill's sails: drawn size and the frame at the axle; a boat's sheet.
	var size := Vector2.ZERO
	var frame := Transform2D.IDENTITY
	var entry: EnvironmentKit.Sheet


var seconds: float = 0.0
var _plan: CountrysideLayout.Plan
## The plan's moving parts in its order (most items do not move), and how many items the
## plan had when they were picked out (a plan grown since is looked through again).
var _live: Array[Live] = []
var _live_from: int = -1
## Per animal: its sheet, cell and size (null sheet: nothing to draw); per circling bird
## (BIRDS_PER_FLOCK): its phase, speed, radius in the circle.
var _herd_entries: Array[EnvironmentKit.Sheet] = []
var _herd_cells := PackedInt32Array()
var _herd_sizes := PackedFloat64Array()
## Per animal: its two running strides (cells; -1 when it hops instead).
var _herd_strides := PackedVector2Array()
## When troops were last looked for near the animals (battle seconds).
var _flee_checked: float = -99.0
## Per animal: how long its current fright lasts (FRIGHT_SECONDS or FLEE_SECONDS).
var _fright_length: PackedFloat32Array = []
var _bird_phases := PackedFloat64Array()
var _bird_speeds := PackedFloat64Array()
var _bird_radii := PackedFloat64Array()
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
	_fright_length.resize(herds)
	_fright_length.fill(FRIGHT_SECONDS)
	_herd_strides.resize(herds)
	_flee_checked = -99.0
	_scattered.resize(roosts)
	_scattered.fill(-99.0)
	_live.clear()
	_live_from = -1
	_herd_entries.clear()
	_herd_cells.resize(herds)
	_herd_sizes.resize(herds)
	for i in herds:
		var kind: Array = HERD_KINDS[clampi(roundi(plan.herds[i].z), 0, HERD_KINDS.size() - 1)]
		var cells := EnvironmentKit.cells(str(kind[0]), str(kind[1]))
		var entry := EnvironmentKit.sheet(str(kind[0]))
		_herd_entries.append(null if cells.is_empty() else entry)
		_herd_cells[i] = cells[0] if not cells.is_empty() else -1
		_herd_sizes[i] = DataConvert.to_float(kind[2])
		_herd_strides[i] = _strides(clampi(roundi(plan.herds[i].z), 0, HERD_KINDS.size() - 1))
	_bird_phases.resize(BIRDS_PER_FLOCK)
	_bird_speeds.resize(BIRDS_PER_FLOCK)
	_bird_radii.resize(BIRDS_PER_FLOCK)
	for b in BIRDS_PER_FLOCK:
		_bird_phases[b] = float(b) * TAU / BIRDS_PER_FLOCK
		_bird_speeds[b] = 0.55 + 0.08 * (b % 3)
		_bird_radii[b] = 34.0 + 10.0 * (b % 4)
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
			_flight[i] = _way_out(i, away.normalized() * (110.0 - away.length() * 0.35))
			_calm_at[i] = seconds + FRIGHT_SECONDS
			_fright_length[i] = FRIGHT_SECONDS
			startled = true
	var roosts := _roosts()
	for i in roosts.size():
		if roosts[i].distance_to(point) < FRIGHT_RADIUS * 1.6:
			_scattered[i] = seconds
			startled = true
	_stale = _stale or startled
	return startled


## Troops at [param troops] (projected px): an animal they come within FLEE_RADIUS of runs
## from the nearest. Looked at once every FLEE_CHECK battle seconds; an animal still running
## keeps its course. Returns whether any animal took flight.
func watch(troops: PackedVector2Array) -> bool:
	if _plan == null or troops.is_empty() or absf(seconds - _flee_checked) < FLEE_CHECK:
		return false
	_flee_checked = seconds
	var fled := false
	for i in _plan.herds.size():
		if seconds < _calm_at[i]:
			continue
		var at := _animal_at(i)
		var nearest := Vector2.INF
		for troop in troops:
			if at.distance_squared_to(troop) < at.distance_squared_to(nearest):
				nearest = troop
		var away := at - nearest
		if away.length() < FLEE_RADIUS:
			var turn := Vector2(away.x, away.y * 0.5).normalized()
			_flight[i] = _way_out(
				i, (turn if not turn.is_zero_approx() else Vector2.LEFT) * FLEE_REACH
			)
			_calm_at[i] = seconds + FLEE_SECONDS
			_fright_length[i] = FLEE_SECONDS
			fled = true
	_stale = _stale or fled
	return fled


## The flight of animal [param i], turned aside where it would end among the trees or in the
## water.
func _way_out(i: int, flight: Vector2) -> Vector2:
	var home := Vector2(_plan.herds[i].x, _plan.herds[i].y)
	for turn: float in [0.0, 0.7, -0.7, 1.4, -1.4, PI]:
		var way := flight.rotated(turn)
		var end := home + way
		if (
			CountryGround.woods_at(_plan, end) < -CountryGround.RAGGED
			and not CountrysideLayout.in_water(_plan, end, _plan.front)
		):
			return way
	return Vector2.ZERO


## Whether animal [param i] is running from a fright now.
func running(i: int) -> bool:
	return _plan != null and i < _calm_at.size() and seconds < _calm_at[i]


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
	for live in _moving():
		var item := live.item
		if not _view.has_point(item.foot):
			continue
		match item.life:
			"smoke":
				CitadelCourt.paint_chimney_smoke(self, live.spot, tick, live.amount)
			"sails":
				_sails(live)
			"fire":
				_fire(live.spot, item.size, live.amount)
			"blaze":  # a plundered cottage (CountrysideVillage): flames in the roof, black smoke
				var roof := live.spot
				CitadelCourt.paint_chimney_smoke(self, roof + Vector2(0.0, -10.0), tick, 2.2)
				_fire(roof, item.size * 2.0, live.amount)
				_fire(roof + Vector2(-22.0, 6.0) * item.size, item.size * 1.4, live.other)
			"glow":
				var pulse := 0.55 + 0.25 * sin(seconds * 3.1) + 0.12 * sin(seconds * 7.7)
				_light(live.spot, 46.0, Color(1.0, 0.55, 0.2, 0.32 * pulse))
			"bob":
				_boat(live)
	_herds()
	_birds()


## The plan's moving parts, picked out of its items once (again if the plan has grown).
func _moving() -> Array[Live]:
	if _live_from == _plan.items.size():
		return _live
	_live.clear()
	_live_from = _plan.items.size()
	for item in _plan.items:
		if item.life.is_empty():
			continue
		var live := Live.new()
		live.item = item
		live.spot = item.foot + item.anchor
		match item.life:
			"smoke":
				live.amount = 1.6 if item.anchor.y < -70.0 else 0.85
			"fire", "blaze":
				live.amount = _phase(hash(item.foot))
				live.other = _phase(hash(item.foot) + 7)
			"sails":
				var span := SAIL_SPAN * item.size / CountrysideSets.BUILDING_SIZE
				live.size = SAILS.get_size() * (span / SAILS.get_width())
				live.frame = Transform2D(0.0, Vector2(1.0, BattleSpace.HEIGHT), 0.0, live.spot)
			"bob":
				live.other = float(hash(item.foot) % 628) * 0.01
				live.entry = EnvironmentKit.sheet(item.sheet)
		_live.append(live)
	return _live


func _sails(live: Live) -> void:
	var turn := fposmod(0.35 + seconds * SAIL_SPEED + live.item.foot.x * 0.01, TAU)
	var size := live.size
	draw_set_transform_matrix(live.frame * Transform2D(turn, Vector2.ZERO))
	draw_texture_rect(SAILS, Rect2(-size * 0.5, size), false, Color(0.86, 0.84, 0.8))
	draw_set_transform_matrix(Transform2D.IDENTITY)


## A fire's flicker phase for [param seed].
static func _phase(seed: int) -> float:
	return float(seed % 997) * 0.37


func _fire(at: Vector2, size: float, phase: float) -> void:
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


func _boat(live: Live) -> void:
	var item := live.item
	var phase := live.other
	var rise := sin(seconds * 1.3 + phase) * 1.6
	var roll := sin(seconds * 0.9 + phase) * 0.025
	var entry := live.entry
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
	var spots := PackedVector2Array()
	spots.resize(_plan.herds.size())
	for i in _plan.herds.size():
		var spot := _animal_at(i)
		if _view.has_point(spot):
			order.append(i)
			spots[i] = spot
	order.sort_custom(func(a: int, b: int) -> bool: return spots[a].y < spots[b].y)
	for i in order:
		var entry := _herd_entries[i]
		if entry == null:
			continue
		if seconds < _calm_at[i] and _herd_strides[i].x >= 0.0:
			_run(i, entry, spots[i])
			continue
		var hop := 0.0
		if seconds < _calm_at[i]:
			hop = absf(sin(seconds * 14.0 + i)) * 3.0
		EnvironmentKit.stamp(
			self, entry, _herd_cells[i], spots[i] - Vector2(0, hop), _herd_sizes[i]
		)


## An animal running in its two strides, turned to the way it runs (the sheet faces east).
func _run(i: int, entry: EnvironmentKit.Sheet, at: Vector2) -> void:
	var stride := _herd_strides[i]
	var cell := int(stride.x) if int(seconds * STRIDE_RATE + i) % 2 == 0 else int(stride.y)
	var west := _flight[i].x < 0.0
	draw_set_transform(at, 0.0, Vector2(-1.0 if west else 1.0, 1.0))
	EnvironmentKit.stamp(self, entry, cell, Vector2.ZERO, _herd_sizes[i])
	draw_set_transform(Vector2.ZERO)


## The two running strides of herd kind [param kind] on its sheet (-1, -1: it hops).
static func _strides(kind: int) -> Vector2:
	var names: Array = RUN_STRIDES[kind]
	if names.size() < 2:
		return Vector2(-1, -1)
	var sheet := str(HERD_KINDS[kind][0])
	var first := EnvironmentKit.cells(sheet, str(names[0]))
	var second := EnvironmentKit.cells(sheet, str(names[1]))
	if first.is_empty() or second.is_empty():
		return Vector2(-1, -1)
	return Vector2(first[0], second[0])


## Where animal [param i] stands now: it ambles round its grazing spot and, after a fright,
## bolts away and wanders slowly back.
func _animal_at(i: int) -> Vector2:
	var home := Vector2(_plan.herds[i].x, _plan.herds[i].y)
	var phase := float(i) * 1.913
	var amble := Vector2(
		sin(seconds * 0.11 + phase) * 22.0, sin(seconds * 0.07 + phase * 1.7) * 9.0
	)
	var elapsed := 1.0 - clampf((_calm_at[i] - seconds) / _fright_length[i], 0.0, 1.0)
	var run := smoothstep(0.0, 0.22, elapsed) * (1.0 - smoothstep(0.4, 1.0, elapsed))
	return home + amble + _flight[i] * run


func _roosts() -> PackedVector2Array:
	if _plan == null:
		return PackedVector2Array()
	return _plan.roosts


func _birds() -> void:
	var roosts := _roosts()
	var near := _view.grow(BIRD_REACH)
	for r in roosts.size():
		if not _view.has_point(roosts[r]):
			continue
		var since := seconds - _scattered[r]
		var alarm := clampf(1.0 - since / 9.0, 0.0, 1.0) if since >= 0.0 else 0.0
		for b in BIRDS_PER_FLOCK:
			var phase := _bird_phases[b] + r * 0.7
			var speed := _bird_speeds[b] + alarm * 0.9
			var radius := _bird_radii[b] + alarm * 140.0
			var angle := seconds * speed + phase
			var lift := 30.0 + 8.0 * sin(seconds * 0.8 + b) + alarm * 90.0
			var at := roosts[r] + Vector2(cos(angle) * radius, sin(angle) * radius * 0.4 - lift)
			if not near.has_point(at):
				continue  # circling off the drawn part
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
