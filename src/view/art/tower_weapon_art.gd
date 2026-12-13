class_name TowerWeaponArt
extends RefCounted
## Moving siege fittings, projected from the same landmarks as their tower frames.

const LEVER := preload("res://assets/art/fortress/grounded/catapult_lever.png")
const CATAPULT_AXLE := Vector2(0.5325, 0.0603)
const LEVER_AXLE := Vector2(0.163, 0.4944)
const LEVER_CUP := Vector2(0.9357, 0.2135)
const BALLISTA_EXIT := Vector2(0.981, 0.126)
## Cocked: the loaded cup is behind the axle and the short counterweight faces the target.
## Only the resting art changes; the real release still uses RELEASE_ANGLE and the same cup.
const REST_ANGLE: float = -2.64
const RELEASE_ANGLE: float = -1.17
const FITTED_LEVER_WIDTH: float = 66.0


## Time since a successful release. A new tower starts loaded, as does an idle tower.
## These two profiles update ready_at only when a shot is emitted.
static func fire_age(entry: SiegeTower, time: float) -> float:
	if entry.ready_at <= 0:
		return float(entry.profile.period)
	return clampf(time - float(entry.ready_at - entry.profile.period), 0.0, entry.profile.period)


static func restock(age: float, period: int) -> float:
	return smoothstep(0.64, 0.93, age / period)


static func lever_angle(age: float, period: int) -> float:
	var recoil := minf(7.0, period * 0.22)
	if age < recoil:
		return RELEASE_ANGLE - sin(age * PI / recoil) * 0.19
	return lerpf(RELEASE_ANGLE, REST_ANGLE, smoothstep(recoil, period * 0.58, age))


static func launch(
	kind: StringName, body: Rect2, pivot_x: float = 0.0, bearing: float = 1.0
) -> Vector2:
	var at := (
		_cup(body, RELEASE_ANGLE)
		if kind == &"catapult"
		else body.position + body.size * BALLISTA_EXIT
	)
	return BattleSpace.facing_x(at, pivot_x, bearing)


static func paint(
	canvas: Node2D,
	entry: SiegeTower,
	body: Rect2,
	time: float,
	operable: bool,
	tint: Color,
	facing: Transform2D
) -> void:
	var catapult := entry.profile.id == &"catapult"
	var period := entry.profile.period
	var age := fire_age(entry, time) if operable else float(period)
	var stock := restock(age, period) if operable else 0.0
	if catapult:
		_lever(canvas, body, lever_angle(age, period), stock, tint, facing)
	else:
		_ballista(canvas, body, age if operable else 0.0, period, stock, tint, facing)
	if operable and entry.ready_at > 0 and age < minf(8.0, period * 0.32):
		_dust(canvas, facing * launch(entry.profile.id, body), age, tint, facing.x.x)


## The lever pivots in field pixels and only then takes the tower's wall-width fit.
## Use the exact same transformed cup for the projectile and the animated lever.
static func fitted_cup(axle: Vector2, fit: Vector2, direction: float, angle: float) -> Vector2:
	var size := LEVER.get_size() * (FITTED_LEVER_WIDTH / LEVER.get_width())
	var relative := (size * (LEVER_CUP - LEVER_AXLE)).rotated(angle)
	return axle + relative * fit * Vector2(direction, 1.0)


static func paint_fitted_lever(
	canvas: Node2D,
	entry: SiegeTower,
	axle: Vector2,
	fit: Vector2,
	direction: float,
	time: float,
	operable: bool,
	tint: Color
) -> void:
	var period := entry.profile.period
	var age := fire_age(entry, time) if operable else float(period)
	var angle := lever_angle(age, period)
	var side := Vector2(direction, 1.0) * fit
	var size := LEVER.get_size() * (FITTED_LEVER_WIDTH / LEVER.get_width())
	var transform := Transform2D(
		Vector2.RIGHT.rotated(angle) * side, Vector2.DOWN.rotated(angle) * side, axle
	)
	canvas.draw_set_transform_matrix(transform)
	canvas.draw_texture_rect(LEVER, Rect2(-size * LEVER_AXLE, size), false, tint)
	canvas.draw_set_transform(Vector2.ZERO)
	var stock := restock(age, period) if operable else 0.0
	if stock > 0.0:
		var cup := fitted_cup(axle, fit, direction, angle)
		ProjectileArt.draw(canvas, &"stone", cup, Vector2(direction, 0.0), Color(tint, stock))
	if operable and entry.ready_at > 0 and age < minf(8.0, period * 0.32):
		var exit := fitted_cup(axle, fit, direction, RELEASE_ANGLE)
		_dust(canvas, exit, age, tint, direction)


static func _lever_size(body: Rect2) -> Vector2:
	return LEVER.get_size() * (body.size.x * 0.75 / LEVER.get_width())


static func _cup(body: Rect2, angle: float) -> Vector2:
	var tip := _lever_size(body) * (LEVER_CUP - LEVER_AXLE)
	return body.position + body.size * CATAPULT_AXLE + tip.rotated(angle)


static func _lever(
	canvas: Node2D, body: Rect2, angle: float, stock: float, tint: Color, facing: Transform2D
) -> void:
	var axle := facing * (body.position + body.size * CATAPULT_AXLE)
	var bearing := facing.x.x
	var size := _lever_size(body)
	canvas.draw_set_transform(axle, angle * bearing, Vector2(bearing, 1.0))
	canvas.draw_texture_rect(LEVER, Rect2(-size * LEVER_AXLE, size), false, tint)
	canvas.draw_set_transform(Vector2.ZERO)
	if stock > 0.0:
		var cup := facing * _cup(body, angle)
		ProjectileArt.draw(canvas, &"stone", cup, Vector2(bearing, 0.0), Color(tint, stock))


static func _ballista(
	canvas: Node2D,
	body: Rect2,
	age: float,
	period: int,
	stock: float,
	tint: Color,
	facing: Transform2D
) -> void:
	var bearing := facing.x.x
	var pull := smoothstep(minf(3.0, period * 0.15), period * 0.85, age)
	var snap := sin(age * 1.29) * (1.0 - smoothstep(0.0, 5.0, age)) * 0.043
	var notch := Vector2(lerpf(0.69, 0.37, pull) + snap, 0.144)
	var string := PackedVector2Array(
		[
			body.position + body.size * Vector2(0.829, 0.101),
			body.position + body.size * notch,
			body.position + body.size * Vector2(0.827, 0.188),
		]
	)
	if bearing < 0.0:
		for i in string.size():
			string[i] = facing * string[i]
	canvas.draw_polyline(string, Color("54402b") * tint, 2.15, true)
	canvas.draw_polyline(string, Color("c9ad79") * tint, 0.91, true)
	if pull > 0.03 and pull < 0.99:
		_windlass(canvas, body, pull, tint, facing)
	if stock > 0.0:
		var tip := body.position + body.size * BALLISTA_EXIT - Vector2((1.0 - stock) * 22.0, 0)
		ProjectileArt.draw(
			canvas,
			&"ballista_bolt",
			facing * tip,
			Vector2(bearing, 0.0),
			Color(tint, minf(stock * 2.3, 1.0))
		)


static func _windlass(
	canvas: Node2D, body: Rect2, pull: float, tint: Color, facing: Transform2D
) -> void:
	var hub := facing * (body.position + body.size * Vector2(0.165, 0.199))
	var bearing := facing.x.x
	var radius := body.size.x * 0.042
	for i in 3:
		var spoke := Vector2.from_angle(pull * 12.0 + float(i) * TAU / 3.0) * Vector2(bearing, 1.0)
		canvas.draw_line(
			hub + spoke * 1.15, hub + spoke * radius, Color("947b56") * tint, 1.0, true
		)


static func _dust(canvas: Node2D, at: Vector2, age: float, tint: Color, bearing: float) -> void:
	var fade := 1.0 - age / 8.0
	for i in 4:
		var drift := Vector2((-1.50 - float(i) * 0.45) * bearing, -0.6 + float(i) * 0.62)
		var speck := at + drift * age
		canvas.draw_circle(
			speck, 1.3 + float(i) * 0.39, Color(Color("c5b29a") * tint, fade * 0.29), true, -1, true
		)
