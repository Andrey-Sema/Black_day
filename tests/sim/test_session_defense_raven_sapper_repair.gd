extends "res://tests/sim/raven_sapper_repair_case.gd"


func test_ordinary_sapper_repairs_naturally_damaged_wall() -> void:
	var expected := await _run_repair(false, [])
	assert_eq(expected.size(), 30)
	if expected.size() != 30 or not NativeBridge.enabled or not NativeBridge.available():
		return
	var actual := await _run_repair(true, expected)
	assert_eq(actual.size(), 30)
