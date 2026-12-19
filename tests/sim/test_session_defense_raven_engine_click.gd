extends "res://tests/sim/raven_engine_case.gd"


func test_click_carried_ladder_switches_to_live_crew() -> void:
	var checked := await _carried(false, [])
	assert_eq(checked.size(), 85)
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var native := await _carried(true, checked)
	assert_eq(native.size(), 85)


func test_landed_ladder_takes_real_wall_archer_fire() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var checked := await _landed(false, [])
	assert_eq(checked.size(), 1240)
	var actual := await _landed(true, checked)
	assert_eq(actual.size(), 1240)
