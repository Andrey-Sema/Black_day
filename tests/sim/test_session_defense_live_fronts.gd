extends "res://tests/sim/defense_scene_case.gd"


func test_fen_bell_live_palisade_reserve() -> void:
	await _play_day("fen_bell", "Fen Bell", 3404, 1045)


func test_sluice_live_ride_and_restore() -> void:
	await _play_day("black_sluice", "Black Sluice", 3336, 584)


func test_fen_live_mixed_escorts() -> void:
	await _play_day("fen_lantern", "Fen Lantern", 3395, 1419)


func test_silt_live_risen() -> void:
	await _play_day("silt_well", "Silt Well", 2627, 1431)


func test_mill_live_mount() -> void:
	await _play_day("tarn_mill", "Tarn Mill open", 1749, 1471)


func test_mill_live_well() -> void:
	await _play_day("tarn_mill", "Tarn Mill", 1749, 1001)


func test_tide_live_recovery() -> void:
	await _play_day("tidevault", "Tidevault recovery", 1312, 1051)


func test_tide_live_well() -> void:
	await _play_day("tidevault", "Tidevault", 1284, 1274)


func test_shale_live_hillside() -> void:
	await _play_day("shale_beacon", "Shale Beacon", 1381, 1100)


func test_lock_live_marshal() -> void:
	await _play_day("last_lock", "Last Lock", 1693, 1125)


func test_storm_live_marshal() -> void:
	await _play_day("storm_breakwater", "Storm Breakwater", 1466, 1100)


func test_cross_live_sortie() -> void:
	await _play_day("tarn_crossroads", "Tarn Crossroads", 1811, 700)


func test_cargo_live_palisade() -> void:
	await _play_day("cargo_wall", "Cargo Wall", 1434, 700)


func test_ferry_live_barn_ride() -> void:
	await _play_day("ferrymen_bank", "Ferrymen Bank", 1838, 585)


func test_watch_live_gate() -> void:
	await _play_day("floodgate_watch", "Floodgate Watch", 1669, 926)


func test_bridge_live_gate() -> void:
	await _play_day("tarn_bridge", "Tarn Bridge", 1585, 700)


func test_harbor_live_evacuation() -> void:
	await _play_day("harbor_refuge", "Harbor Refuge", 1509, 520)


func test_pier_live_drill_company() -> void:
	await _play_day("saltbreak_pier", "Saltbreak Pier", 1365, 686)


func test_causeway_live_reserve_before_wheel() -> void:
	await _play_day("troll_causeway", "Troll Causeway", 4652, 360)
	await frames(3)


func test_river_live_after_retinues() -> void:
	await _play_day("river_ash", "River of Ash", 2661, 686)
	await frames(3)


func test_quay_live_after_airborne_arrivals() -> void:
	await _play_day("silver_quay", "Silver Quay", 4628, 1371)
	await frames(3)


func test_evac_live_partial_crossing() -> void:
	await _play_day("bracken_rise", "Bracken Rise", 3185, 520)
	await frames(3)


func test_ford_live_between_marshal_and_echelon() -> void:
	await _play_day("hushed_gates", "Hushed Gates", 2232, 1400)
	await frames(3)


func test_chalk_live_before_faction_reserve() -> void:
	await _play_day("chalk_port", "Chalk Port", 2318, 360)
	await frames(3)


func test_oath_brass_wheel_checkpoint() -> void:
	await _play_day("brass_gate", "Brass Gate", 2049, 360)
	await frames(3)


func test_oath_daybreak_reserve_checkpoint() -> void:
	await _play_day("daybreak", "Daybreak", 2104, 360)
	await frames(3)


func test_double_torch_checkpoint() -> void:
	await _open(true, "torch_vale")
	await _campaign_checkpoint("Torch Vale", 2109)
	scene.queue_free()
	await frames(3)


func test_double_drum_split_checkpoint() -> void:
	await _open(true, "drum_keep")
	await _campaign_checkpoint("Drum Keep", 2073)
	scene.queue_free()
	await frames(3)


func test_bell_shield_captain_at_pending_reserve_checkpoint() -> void:
	await _play_day("bellfoundry", "Bellfoundry", 2442, 360)
	await frames(3)


func test_ash_citadel_pending_reserve_checkpoint() -> void:
	await _play_day("ash_citadel", "Ash Citadel", 2274, 1045)
	await frames(3)
