class_name SteadyAngle
extends RefCounted
## Sines and angles that are the same on every system, bit for bit those of the C++ battle
## (native/src/steady_angle.hpp, where the reasons are). Vector2.angle_to, rotated and
## from_angle ask the C library of the system, which rounds the last bit its own way.
## Results are rounded to 32 bits, as Vector2 keeps them.

const HALF_PI: float = 1.5707963267948966
## Quarters of a turn in a radian, times 2^24.
const QUARTERS: float = 10680707.430881744
const ATAN: Array[float] = [
	0.3333333333333293,
	-0.19999999999876483,
	0.14285714272503466,
	-0.11111110405462356,
	0.09090887133436507,
	-0.0769187620504483,
	0.06661073137387531,
	-0.058335701337905735,
	0.049768779946159324,
	-0.036531572744216916,
	0.016285820115365782,
]


static func atan2_steady(y: float, x: float) -> float:
	var side := -1.0 if y < 0.0 or (y == 0.0 and 1.0 / y < 0.0) else 1.0
	if y == 0.0:
		return _single(side * PI) if x < 0.0 or (x == 0.0 and 1.0 / x < 0.0) else y
	if x == 0.0:
		return _single(side * PI * 0.5)
	var angle := _atan(absf(y / x))
	return _single(side * (PI - angle if x < 0.0 else angle))


## Vector2.from_angle.
static func direction(angle: float) -> Vector2:
	var x := _single(angle)
	if not is_finite(x):
		return Vector2(NAN, NAN)
	if absf(x) >= 120.0:
		x = fmod(x, 4.0 * HALF_PI)
	var quarter := floori((int(x * QUARTERS) + 0x800000) / 16777216.0)
	x -= quarter * HALF_PI
	var x2 := x * x
	var x4 := x2 * x2
	var s := (
		(x + x * x2 * -0.16666654943701084)
		+ x * x2 * x2 * (0.008332178146138854 + x2 * -0.00019517298981385725)
	)
	var c := (
		((1.0 + x2 * -0.49999999725108224) + x4 * 0.041666623324344516)
		+ x4 * x2 * (-0.001388676379437604 + x2 * 2.4390450703564542e-05)
	)
	match posmod(quarter, 4):
		0:
			return Vector2(c, s)
		1:
			return Vector2(-s, c)
		2:
			return Vector2(-c, -s)
	return Vector2(s, -c)


## Vector2.rotated.
static func rotated(v: Vector2, angle: float) -> Vector2:
	var by := direction(angle)
	return Vector2(
		_single(v.x * by.x) - _single(v.y * by.y), _single(v.x * by.y) + _single(v.y * by.x)
	)


## Vector2.angle_to.
static func between(from: Vector2, to: Vector2) -> float:
	return atan2_steady(from.cross(to), from.dot(to))


static func _single(value: float) -> float:
	return Vector2(value, 0.0).x


## Of a number not below zero.
static func _atan(x: float) -> float:
	var t := x
	var high := 0.0
	var low := 0.0
	if t >= 2.4375:
		t = -1.0 / t
		high = 1.5707963267948966
		low = 6.123233995736766e-17
	elif t >= 1.1875:
		t = (t - 1.5) / (1.0 + 1.5 * t)
		high = 0.982793723247329
		low = 1.3903311031230998e-17
	elif t >= 0.6875:
		t = (t - 1.0) / (t + 1.0)
		high = 0.7853981633974483
		low = 3.061616997868383e-17
	elif t >= 0.4375:
		t = (2.0 * t - 1.0) / (2.0 + t)
		high = 0.4636476090008061
		low = 2.2698777452961687e-17
	var z := t * t
	var sum := 0.0
	for i in range(ATAN.size() - 1, -1, -1):
		sum = sum * z + ATAN[i]
	return high - ((t * (z * sum) - low) - t)
