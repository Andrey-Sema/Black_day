extends "res://tests/sim/raven_hardware_case.gd"


func test_live_hardware_uses_ordinary_orders_and_replay() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var expected := await _hardware(false, true, [])
	assert_eq(expected.size(), 215)
	if expected.size() != 215:
		return
	var actual := await _hardware(true, true, expected)
	assert_eq(actual.size(), 215)
