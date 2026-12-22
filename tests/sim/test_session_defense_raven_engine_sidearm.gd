extends "res://tests/sim/raven_engine_case.gd"


func test_ladder_order_changes_to_sidearm_when_holding_fire() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var checked := await _landed(false, [], true)
	assert_eq(checked.size(), 1240)
	var actual := await _landed(true, checked, true)
	assert_eq(actual.size(), 1240)
