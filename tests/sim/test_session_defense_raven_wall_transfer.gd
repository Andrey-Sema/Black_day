extends "res://tests/sim/raven_wall_transfer_case.gd"


func test_real_rampart_reassignment_matches_reference() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _wall_case(false, false, [])
	assert_eq(expected.size(), 108)
	if expected.size() != 108:
		return
	var actual := await _wall_case(true, false, expected)
	assert_eq(actual.size(), 108)
