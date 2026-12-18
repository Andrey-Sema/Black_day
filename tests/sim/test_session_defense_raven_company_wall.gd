extends "res://tests/sim/raven_company_rampart_case.gd"


func test_two_posted_squads_share_a_wall_destination() -> void:
	await _check(false, 104)


func test_occupied_company_destination_retains_both_posts() -> void:
	await _check(true, 30)


func _check(occupied: bool, ticks: int) -> void:
	var expected := await _run_company(false, occupied, [])
	assert_eq(expected.size(), ticks)
	if expected.size() != ticks or not NativeBridge.enabled or not NativeBridge.available():
		return
	var actual := await _run_company(true, occupied, expected)
	assert_eq(actual.size(), ticks)
