extends "res://tests/sim/raven_group_gate_case.gd"


func test_visible_gate_and_shift_return() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var ids := PackedInt32Array([2])
	var expected := await _passage(false, false, ids, [])
	if expected.size() == 520 or expected.is_empty():
		fail("no reference crossing")
		return
	var actual := await _passage(true, false, ids, expected)
	assert_eq(actual.size(), expected.size())
