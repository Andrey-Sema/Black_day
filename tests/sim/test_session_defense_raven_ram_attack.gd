extends "res://tests/sim/raven_hardware_case.gd"


func test_live_hardware_uses_ordinary_orders_and_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _hardware(false, false, [])
	assert_eq(expected.size(), 614)
	if expected.size() != 614:
		return
	var actual := await _hardware(true, false, expected)
	assert_eq(actual.size(), 614)
