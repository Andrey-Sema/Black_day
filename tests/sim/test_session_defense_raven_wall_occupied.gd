extends "res://tests/sim/raven_wall_transfer_case.gd"


func test_real_rampart_reassignment_matches_reference() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _wall_case(false, true, [])
	assert_eq(expected.size(), 30)
	if expected.size() != 30:
		return
	var actual := await _wall_case(true, true, expected)
	assert_eq(actual.size(), 30)
