extends "res://tests/sim/raven_order_pair_case.gd"


func test_open_and_exit_at_tick_one() -> void:
	await _check("open", 1)


func test_move_and_close_then_queue_from_same_tick() -> void:
	await _check("close", 70)


func test_hold_fire_and_move_at_tick_one() -> void:
	await _check("fire", 30)


func _check(variant: String, lower: int) -> void:
	var expected := await _paired_run(false, variant, [])
	assert_true(expected.size() >= lower)
	if not NativeBridge.enabled or not NativeBridge.available() or expected.size() < lower:
		return
	var actual := await _paired_run(true, variant, expected)
	assert_eq(actual.size(), expected.size())
