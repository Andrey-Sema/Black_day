extends "res://tests/sim/defense_scene_case.gd"


func test_bell_shield_captain_at_pending_reserve_checkpoint() -> void:
	await _play_day("bellfoundry", "Bellfoundry", 2979, 360)
	await frames(3)
