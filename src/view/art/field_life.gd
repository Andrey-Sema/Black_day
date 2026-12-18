class_name FieldLife
extends Node2D
## Life on the open battlefield itself (0.24.0), where the countryside's herds and roosts
## (CountryLife) never come: flocks of birds pecking on the meadow - pigeons and sparrows in
## summer, rooks and starlings in autumn, crows in winter and over the ash - that take wing
## when troops come near or the player clicks among them, wheel over the field and settle
## again away from the fighting; and what drifts in the air with the season: falling leaves,
## ash flakes and embers, thistledown and butterflies. Pure view on the battle's clock (it
## holds still while the battle pauses): hashes, no generator, nothing read back by the battle. The
## troops it shies from are copied in [method watch] after SimRunner.collect. Before the
## battle clock starts (deployment) it runs on real time.

enum Kind { CORVID, PIGEON, SPARROW, STARLING }

## A flock rises when a soldier comes this near (projected px), and settles at least this
## far from any.
const ALARM_RADIUS: float = 120.0
const SETTLE_CLEAR: float = 230.0
const FLIGHT_SPEED: float = 150.0
## Birds hop to another patch of the meadow now and then, even with no one about (seconds).
const RESTLESS := Vector2(35.0, 80.0)
## Kept this far inside the field, and off the fortress (projected px).
const MARGIN: float = 70.0
## How far past the screen's edge birds and drift are drawn (projected px).
const SEEN_MARGIN: float = 40.0
## A bird's beak.
const BEAK := Color("4a4036")

## Per kind: body, head and wing colours, body length (px).
const LOOKS: Array[Array] = [
	[Color("211e21"), Color("2c292c"), Color("3a3639"), 3.4],
	[Color("8b8e97"), Color("6a6f7c"), Color("a3a6ae"), 2.9],
	[Color("7b5a3b"), Color("8d7357"), Color("a88a63"), 2.1],
	[Color("2a2b35"), Color("33303a"), Color("4a4a58"), 2.5],
]
## Kinds met in each season.
const SEASON_BIRDS: Dictionary[String, Array] = {
	"summer": [Kind.PIGEON, Kind.SPARROW, Kind.PIGEON],
	"autumn": [Kind.CORVID, Kind.STARLING, Kind.CORVID],
	"winter": [Kind.CORVID, Kind.CORVID, Kind.SPARROW],
	"ash": [Kind.CORVID, Kind.CORVID, Kind.CORVID],
}


class Flock:
	extends RefCounted
	var kind: int = Kind.PIGEON
	var count: int = 6
	var seed: int = 0
	var at := Vector2.ZERO  ## where it pecks (or where it took off from)
	var to := Vector2.ZERO  ## where it flies to
	var flying: bool = false
	var since: float = 0.0  ## seconds in this state
	var span: float = 1.0  ## seconds the flight takes
	var restless: float = 60.0  ## seconds on the ground before it hops on by itself
	## Per bird, what stays the same until the flock lands somewhere new (a new seed): its
	## place in the flock, when it pecks and turns, which way it faces and how fast it flaps.
	## Worked out by FieldLife.shape, not on each drawing.
	var shaped_seed: int = 0
	var shaped_count: int = -1
	var offsets := PackedVector2Array()
	var phases := PackedFloat64Array()
	var facings := PackedFloat64Array()
	var flaps := PackedFloat64Array()


## The flying birds and the drift, over the troops (the flocks on the ground are under them).
class Airborne:
	extends Node2D
	var life: FieldLife

	func _draw() -> void:
		if life != null:
			life.draw_sky(self)


var flocks: Array[Flock] = []
var season: String = "summer"
var seconds: float = 0.0
var night: bool = false
var _prelude: float = 0.0  ## real seconds before the battle clock starts (deployment)
var _battle_started: bool = false
var _zone := Rect2()
var _keep_off := Rect2()
var _troops := PackedVector2Array()
var _view := Rect2()
var _sky := Airborne.new()
## Redrawn at most RedrawPace.MAX_RATE times a second, and only when something has changed
## since the last drawing (the clock, the night, the view).
var _pace := RedrawPace.new()
var _stale: bool = true
## The season's drift in the air, its seeds kept per tile (FieldDrift).
var _drift := FieldDrift.new()


func _init() -> void:
	_sky.life = self
	_sky.z_as_relative = false
	_sky.z_index = 1
	add_child(_sky)


## Takes the field: [param field] the whole projected field, [param fortress] the projected
## castle within its walls (no flock settles there), the scene's [param season_name] and
## [param seed].
func take(field: Rect2, fortress: Rect2, season_name: String, seed: int) -> void:
	season = season_name if SEASON_BIRDS.has(season_name) else "summer"
	_zone = field.grow(-MARGIN)
	_keep_off = fortress.grow(MARGIN)
	flocks.clear()
	if not _zone.has_area():
		queue_redraw()
		return
	var wanted := clampi(roundi(_zone.get_area() / 520000.0), 3, 9)
	var kinds: Array = SEASON_BIRDS[season]
	for i in wanted:
		var flock := Flock.new()
		flock.seed = seed * 131 + i * 17
		var kind: int = kinds[i % kinds.size()]
		flock.kind = kind
		flock.count = 5 + int(_h(flock.seed, 1) * 5.0)
		flock.at = _spot(flock.seed, 2, PackedVector2Array())
		flock.to = flock.at
		flock.restless = lerpf(RESTLESS.x, RESTLESS.y, _h(flock.seed, 3))
		shape(flock)
		flocks.append(flock)
	queue_redraw()


func clear() -> void:
	flocks.clear()
	_prelude = 0.0
	_battle_started = false
	seconds = 0.0
	_zone = Rect2()
	queue_redraw()
	_sky.queue_redraw()


## This frame: the battle's clock [param at] (seconds), the [param troops] about (projected
## points) and whether it is [param is_night] (birds roost).
func watch(at: float, troops: PackedVector2Array, is_night: bool) -> void:
	# Before the battle clock runs (deployment) life goes on in real time; after, it follows
	# the battle clock (so a paused battle holds still) without jumping back.
	_battle_started = at > 0.0
	var step := clampf(_prelude + at - seconds, 0.0, 0.25)
	_stale = _stale or seconds != _prelude + at or night != is_night
	seconds = _prelude + at
	_troops = troops
	night = is_night
	if step > 0.0:
		for flock in flocks:
			_advance(flock, step)


## A click at [param point]: a flock there takes wing. Returns whether one did.
func poke(point: Vector2) -> bool:
	var startled := false
	for flock in flocks:
		if not flock.flying and flock.at.distance_to(point) < ALARM_RADIUS * 1.2:
			_take_off(flock, point)
			startled = true
	_stale = _stale or startled
	return startled


func _advance(flock: Flock, step: float) -> void:
	flock.since += step
	if flock.flying:
		if flock.since >= flock.span:
			flock.flying = false
			flock.at = flock.to
			flock.since = 0.0
			flock.seed += 7
			flock.restless = lerpf(RESTLESS.x, RESTLESS.y, _h(flock.seed, 3))
			shape(flock)
		return
	if night:
		return
	var threat := _nearest_troop(flock.at)
	if threat.distance_to(flock.at) < ALARM_RADIUS:
		_take_off(flock, threat)
	elif flock.since > flock.restless:
		_take_off(flock, flock.at + Vector2(_h(flock.seed, 9) - 0.5, 0.3).normalized() * 40.0)


## Rises away from [param scare] toward a quiet patch of the meadow.
func _take_off(flock: Flock, scare: Vector2) -> void:
	var away := flock.at - scare
	away = (
		away.normalized() if away.length() > 1.0 else Vector2.RIGHT.rotated(_h(flock.seed, 4) * TAU)
	)
	var best := Vector2.INF
	for k in 10:
		var turn := (_h(flock.seed, 20 + k) - 0.5) * PI * 1.2
		var reach := lerpf(240.0, 560.0, _h(flock.seed, 40 + k))
		var spot := _clamp(flock.at + away.rotated(turn) * reach)
		if _clear(spot):
			best = spot
			break
	if not best.is_finite():
		best = _spot(flock.seed, 60, _troops)
	flock.to = best
	flock.flying = true
	flock.since = 0.0
	flock.span = maxf(2.5, flock.at.distance_to(best) / FLIGHT_SPEED + 1.5)


func _clamp(point: Vector2) -> Vector2:
	var p := point.clamp(_zone.position, _zone.end)
	if _keep_off.has_point(p):
		p.x = (
			_keep_off.end.x + 10.0
			if p.x > _keep_off.get_center().x
			else _keep_off.position.x - 10.0
		)
		p = p.clamp(_zone.position, _zone.end)
	return p


func _clear(point: Vector2) -> bool:
	if _keep_off.has_point(point):
		return false
	for troop in _troops:
		if troop.distance_squared_to(point) < SETTLE_CLEAR * SETTLE_CLEAR:
			return false
	return true


## A quiet patch of the zone for [param seed] (the first of a few tries that is clear).
func _spot(seed: int, salt: int, troops: PackedVector2Array) -> Vector2:
	var spot := _zone.get_center()
	for k in 12:
		spot = _zone.position + Vector2(_h(seed, salt + k), _h(seed, salt + 50 + k)) * _zone.size
		if _keep_off.has_point(spot):
			continue
		var quiet := true
		for troop in troops:
			if troop.distance_squared_to(spot) < SETTLE_CLEAR * SETTLE_CLEAR:
				quiet = false
				break
		if quiet:
			return spot
	return _clamp(spot)


func _nearest_troop(point: Vector2) -> Vector2:
	var best := Vector2.INF
	for troop in _troops:
		if troop.distance_squared_to(point) < best.distance_squared_to(point):
			best = troop
	return best


## Works out what stays the same for each bird of [param flock] until it lands somewhere new
## (its seed changes): when it is taken or lands, or its seed or size is set by hand.
static func shape(flock: Flock) -> void:
	flock.shaped_seed = flock.seed
	flock.shaped_count = flock.count
	flock.offsets.resize(flock.count)
	flock.phases.resize(flock.count)
	flock.facings.resize(flock.count)
	flock.flaps.resize(flock.count)
	var radius := 14.0 + flock.count * 2.2
	for i in flock.count:
		var offset := Vector2(_h(flock.seed, 100 + i) - 0.5, (_h(flock.seed, 120 + i) - 0.5) * 0.6)
		offset *= radius * 2.0
		flock.offsets[i] = offset
		flock.phases[i] = _h(flock.seed, 200 + i) * TAU
		flock.facings[i] = 1.0 if _h(flock.seed, 220 + i) > 0.5 else -1.0
		flock.flaps[i] = 16.0 + _h(flock.seed, 300 + i) * 5.0


## Shapes [param flock] again if its seed or size changed since it was last shaped.
static func _shaped(flock: Flock) -> void:
	if flock.shaped_seed != flock.seed or flock.shaped_count != flock.count:
		shape(flock)


## Where flock bird [param i] is: on the ground (z 0) or in the air (z its height).
func bird_at(flock: Flock, i: int) -> Vector3:
	_shaped(flock)
	var offset := flock.offsets[i]
	if not flock.flying:
		return Vector3(flock.at.x + offset.x, flock.at.y + offset.y, 0.0)
	var p := clampf(flock.since / flock.span, 0.0, 1.0)
	var ease := p * p * (3.0 - 2.0 * p)
	var centre := flock.at.lerp(flock.to, ease)
	var high := minf(80.0, 22.0 + flock.span * 9.0)
	var lift := sin(PI * p) * high + (1.0 - absf(1.0 - 2.0 * p)) * 6.0
	var spread := 1.0 + 1.4 * sin(PI * p)
	var wobble := (
		Vector2(sin(seconds * 2.1 + i * 1.7), cos(seconds * 1.6 + i * 2.3) * 0.5)
		* 6.0
		* sin(PI * p)
	)
	var at := centre + offset * spread + wobble
	return Vector3(at.x, at.y, lift)


func _process(delta: float) -> void:
	if not _battle_started:
		_prelude += delta
	pace(Time.get_ticks_usec())


## Redraws the flocks and the sky if they changed and it is time (real [param now_usec]), or
## at once if the view has moved past the last drawing. Returns whether it redraws.
func pace(now_usec: int) -> bool:
	if flocks.is_empty() and not _zone.has_area():
		return false
	var screen := _screen()
	_stale = _stale or screen.grow(SEEN_MARGIN) != _view
	if not _stale or not _pace.due(now_usec, not _view.encloses(screen)):
		return false
	_stale = false
	queue_redraw()
	_sky.queue_redraw()
	return true


## The part of the field on screen (projected px), from the canvas this node is drawn on.
func _screen() -> Rect2:
	var viewport := get_viewport()
	if viewport == null:
		return Rect2()
	var screen := Rect2(Vector2.ZERO, viewport.get_visible_rect().size)
	return get_global_transform_with_canvas().affine_inverse() * screen


## The part drawn: the screen and a margin, so a short pan between redraws shows no edge.
func _seen() -> Rect2:
	return _screen().grow(SEEN_MARGIN)


func _draw() -> void:
	_view = _seen()
	if night:
		return
	for flock in flocks:
		for i in flock.count:
			var bird := bird_at(flock, i)
			var ground := Vector2(bird.x, bird.y)
			if not _view.has_point(ground):
				continue
			if bird.z > 0.5:
				# The shadow of a bird in the air, fainter the higher it flies.
				var shade := 0.2 * (1.0 - minf(bird.z / 90.0, 0.8))
				draw_set_transform(ground, 0.0, Vector2(1.0, 0.45))
				draw_circle(Vector2.ZERO, 2.2, Color(0.08, 0.08, 0.06, shade))
				draw_set_transform(Vector2.ZERO)
			else:
				_pecking(flock, i, ground)


func _pecking(flock: Flock, i: int, at: Vector2) -> void:
	var look: Array = LOOKS[flock.kind]
	var length: float = look[3]
	var body_colour: Color = look[0]
	var head_colour: Color = look[1]
	var wing_colour: Color = look[2]
	var phase := flock.phases[i]
	var facing := flock.facings[i]
	# Turns about now and then, pecks in short bursts.
	if sin(seconds * 0.37 + phase) > 0.7:
		facing = -facing
	var peck := (
		maxf(0.0, sin(seconds * 7.0 + phase)) if sin(seconds * 0.9 + phase * 2.0) > 0.2 else 0.0
	)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2(0.4, 0.0), length * 0.55, Color(0.08, 0.08, 0.06, 0.22))
	draw_set_transform(Vector2.ZERO)
	var body := at + Vector2(0.0, -length * 0.5)
	draw_set_transform(body, 0.0, Vector2(1.0, 0.62))
	draw_circle(Vector2.ZERO, length * 0.5, body_colour)
	draw_set_transform(Vector2.ZERO)
	draw_line(
		body + Vector2(-facing * length * 0.35, -0.2),
		body + Vector2(-facing * length * 0.95, -0.6),
		wing_colour,
		1.1
	)
	var head := body + Vector2(facing * length * 0.48, -length * 0.32 + peck * length * 0.55)
	draw_circle(head, length * 0.26, head_colour)
	draw_line(head, head + Vector2(facing * length * 0.28, peck * 0.6), BEAK, 0.8)


## Draws the birds in the air and the season's drift on [param canvas] (the Airborne child).
func draw_sky(canvas: Node2D) -> void:
	_view = _seen()
	if not night:
		for flock in flocks:
			if not flock.flying:
				continue
			for i in flock.count:
				var bird := bird_at(flock, i)
				var at := Vector2(bird.x, bird.y - bird.z)
				if _view.has_point(at):
					_flying(canvas, flock, i, at)
	_drift.season = season
	_drift.seconds = seconds
	_drift.night = night
	_drift.draw(canvas, _view)


func _flying(canvas: Node2D, flock: Flock, i: int, at: Vector2) -> void:
	var look: Array = LOOKS[flock.kind]
	var length: float = look[3]
	var body_colour: Color = look[0]
	var head_colour: Color = look[1]
	var wing_colour: Color = look[2]
	var heading := signf(flock.to.x - flock.at.x)
	heading = heading if heading != 0.0 else 1.0
	var flap := sin(seconds * flock.flaps[i] + i)
	var span := length * 1.25
	var tip := Vector2(0.0, -flap * span * 0.75)
	canvas.draw_line(at, at + Vector2(-span * 0.9, 0.0) + tip, wing_colour, 1.2)
	canvas.draw_line(at, at + Vector2(span * 0.9, 0.0) + tip, wing_colour, 1.2)
	canvas.draw_set_transform(at, 0.0, Vector2(1.0, 0.55))
	canvas.draw_circle(Vector2.ZERO, length * 0.45, body_colour)
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_circle(at + Vector2(heading * length * 0.5, -0.3), length * 0.22, head_colour)


static func _h(seed: int, salt: int) -> float:
	return float(absi(hash(Vector2i(seed, salt))) % 100003) / 100003.0
