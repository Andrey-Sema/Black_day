extends TestCase
## The angles of the battle do not depend on the system (src/sim/steady_angle.gd and
## native/src/steady_angle.hpp).

## Of the same numbers by the C++ header. One bit off on any system fails here.
const CPP_BITS: int = 193307029


func test_angles_are_those_of_cpp_to_the_last_bit() -> void:
	var bits := 0
	var state := 1
	for i in 20000:
		var at := PackedFloat32Array()
		for k in 3:
			state = (state * 1103515245 + 12345) % 2147483648
			at.append(state / 2147483648.0 - 0.5)
		var way := SteadyAngle.rotated(Vector2(at[0], at[1]), at[2] * 14.0)
		var found := PackedFloat32Array(
			[way.x, way.y, SteadyAngle.between(Vector2(at[0], at[1]), Vector2(at[1], at[2]))]
		)
		for word in found.to_byte_array().to_int32_array():
			bits = (bits * 31 + (word & 0xFFFFFFFF)) % 1000000007
	assert_eq(bits, CPP_BITS)


func test_corners() -> void:
	# GDScript keeps 0.0 and -0.0 of one script as one constant: the negative one is computed.
	var zero := Vector2.ZERO.x
	var below := zero * -1.0
	assert_eq(SteadyAngle.atan2_steady(0.0, 1.0), 0.0)
	assert_true(is_equal_approx(SteadyAngle.atan2_steady(zero, -1.0), PI))
	assert_true(is_equal_approx(SteadyAngle.atan2_steady(below, -1.0), -PI))
	assert_true(is_equal_approx(SteadyAngle.atan2_steady(-2.0, 0.0), -PI * 0.5))
	assert_eq(SteadyAngle.atan2_steady(0.0, 0.0), 0.0)
	assert_eq(SteadyAngle.direction(0.0), Vector2.RIGHT)
	assert_true(SteadyAngle.direction(1000.0).is_equal_approx(Vector2.from_angle(1000.0)))
	assert_true(SteadyAngle.direction(-3.0).is_equal_approx(Vector2.from_angle(-3.0)))
	assert_false(SteadyAngle.direction(INF).is_finite())
