class_name SmokeScreenArt
extends RefCounted
## The saboteurs' smoke screen (AssaultDirector.smoke): a bank of soft billows that rises,
## drifts with the wind and thins out before it lifts, instead of one flat grey disc. The bank
## covers the circle the simulation hides shooters' targets in (director.smoke_radius); the
## billows are only a picture of it. Pure function of the time: the same frame on replay.

## Billows in the bank.
const PUFFS: int = 22
## How long a screen hangs (AssaultDirector._smoke_attack, NightRaid.SMOKE_SECONDS): the bank
## swells over its first second and thins out over its last two.
const LIFE: float = 7.0
const SWELL: float = 1.0
const FADE: float = 2.0
## Wind drift (projected px per second), from the north-west like the light.
const WIND := Vector2(5.0, -2.5)
## Rings per billow, from the rim in: the overlap gives a soft edge and a denser core.
const RINGS: int = 4
const SMOKE := Color(0.70, 0.71, 0.68)
const SUNLIT := Color(0.86, 0.85, 0.80)
const SHADE := Color(0.44, 0.46, 0.44)


## Paints the screen centred at [param center] (world px) of [param radius] on
## [param canvas] at [param time] (ticks, fractional) for a screen that lifts at [param until].
static func paint(
	canvas: CanvasItem, center: Vector2, radius: float, time: float, until: int, rate: float
) -> void:
	var left := (float(until) - time) / rate
	var age := LIFE - left
	var strength := thickness(left)
	if strength <= 0.0:
		return
	var seconds := time / rate
	for i in PUFFS:
		var puff := _puff(i, center, radius, age, seconds)
		var size := puff.z
		var at := Vector2(puff.x, puff.y)
		var density := 0.24 * strength * (0.75 + 0.25 * _noise(i, 7.0))
		# A darker underside, then the billow, then its sunlit crown.
		canvas.draw_circle(
			at + Vector2(size * 0.12, size * 0.18), size, Color(SHADE, density * 0.4)
		)
		for ring in RINGS:
			var k := 1.0 - float(ring) / float(RINGS)
			canvas.draw_circle(at, size * k, Color(SMOKE, density / float(RINGS) * 1.6))
		canvas.draw_circle(
			at - Vector2(size * 0.25, size * 0.3), size * 0.45, Color(SUNLIT, density * 0.45)
		)


## How thick the bank stands with [param left] seconds to go: it swells in over its first
## second, holds, and thins out to nothing over its last two.
static func thickness(left: float) -> float:
	if left <= 0.0:
		return 0.0
	return clampf(left / FADE, 0.0, 1.0) * clampf((LIFE - left) / SWELL, 0.15, 1.0)


## Billow [param index]: its screen centre (x, y) and radius (z) at [param age] seconds.
static func _puff(
	index: int, center: Vector2, radius: float, age: float, seconds: float
) -> Vector3:
	# A sunflower spread fills the circle evenly without a visible lattice.
	var angle := float(index) * 2.39996 + _noise(index, 1.0) * 0.6
	var reach := radius * 0.82 * sqrt((float(index) + 0.5) / float(PUFFS))
	var ground := center + Vector2.from_angle(angle) * reach
	var size := radius * (0.30 + 0.16 * _noise(index, 3.0)) * (1.0 + 0.18 * age / LIFE)
	var drift := WIND * age * (0.6 + 0.8 * _noise(index, 5.0))
	var sway := Vector2(sin(seconds * 0.7 + float(index)), cos(seconds * 0.5 + float(index) * 1.7))
	var at := BattleSpace.project(ground) + drift + sway * 2.0 - Vector2(0.0, size * 0.35)
	return Vector3(at.x, at.y, size)


## A fixed value in [0, 1) for billow [param index] and channel [param salt].
static func _noise(index: int, salt: float) -> float:
	var value := sin(float(index) * 12.9898 + salt * 78.233) * 43758.5453
	return value - floorf(value)
