extends TestCase
## The Windows benchmark stand (docs/performance/WINDOWS_BENCH.md): scenario, statistics,
## report files, the simulation-path probe and the guard of a player's user folder.

const SCENARIO: String = "res://tools/bench/scenarios/raven_keep_day1.json"


func _scenario(changes: Dictionary) -> BenchConfig:
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(SCENARIO))
	data.merge(changes, true)
	return BenchConfig.parse(JSON.stringify(data), "res://tools/bench/scenarios")


func test_the_shipped_scenario_and_save_load_on_this_build() -> void:
	var config := BenchConfig.parse(
		FileAccess.get_file_as_string(SCENARIO), SCENARIO.get_base_dir()
	)
	assert_true(config.is_valid(), "valid: %s" % ", ".join(config.errors))
	assert_eq(config.save_path, "res://tools/bench/saves/raven_keep_day1.json", "save beside it")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(FileAccess.get_file_as_string(config.save_path), db)
	assert_true(profile != null, "this build reads the bench save (else regenerate it)")
	if profile != null:
		assert_eq(profile.battle.phase, CampaignState.Phase.MORNING, "a morning before a battle")
		assert_eq(profile.battle.day, 1, "day 1")


func test_scenario_errors_are_reported() -> void:
	assert_false(_scenario({"schema": 2}).is_valid(), "schema")
	assert_false(_scenario({"save": ""}).is_valid(), "save required")
	assert_false(_scenario({"window": [100, 100]}).is_valid(), "tiny window")
	assert_false(_scenario({"camera": {"keys": [[0, 0, 0, 9.0]]}}).is_valid(), "zoom range")
	var backwards := {"keys": [[5, 0, 0, 1.0], [2, 0, 0, 1.0]]}
	assert_false(_scenario({"camera": backwards}).is_valid(), "keys go forward")
	var short := {"loop_s": 5, "keys": [[0, 0, 0, 1.0], [10, 0, 0, 1.0]]}
	assert_false(_scenario({"camera": short}).is_valid(), "loop covers the keys")
	assert_false(_scenario({"battle": {"speed": 5}}).is_valid(), "speed x1..x3")
	assert_false(BenchConfig.parse("[1]", "").is_valid(), "not an object")


func test_the_release_check_can_stop_after_the_battle_window() -> void:
	assert_false(_scenario({}).stop_after_window, "the shipped scenario runs every segment")
	var shipped: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(SCENARIO))
	var battle: Dictionary = shipped.get("battle", {})
	battle["stop_after_window"] = true
	var short := _scenario({"battle": battle})
	assert_true(short.is_valid(), ", ".join(short.errors))
	assert_true(short.stop_after_window, "tools/release/release_check.py sets it")


func test_the_camera_route_interpolates_and_repeats() -> void:
	var route := {"loop_s": 20, "keys": [[0, 0, 0, 1.0], [10, 100, -50, 0.5], [20, 0, 0, 1.0]]}
	var config := _scenario({"camera": route})
	assert_true(config.is_valid(), ", ".join(config.errors))
	assert_eq(config.camera_at(0.0), Vector3(0, 0, 1.0), "start")
	assert_eq(config.camera_at(5.0), Vector3(50, -25, 0.75), "halfway")
	assert_eq(config.camera_at(10.0), Vector3(100, -50, 0.5), "key")
	assert_eq(config.camera_at(25.0), Vector3(50, -25, 0.75), "the loop starts again")
	var still := _scenario({"camera": {"keys": [[0, 30, 40, 0.8]]}})
	assert_eq(still.camera_at(99.0), Vector3(30, 40, 0.8), "one key: a still camera")


func test_segment_statistics() -> void:
	var segment := BenchSegment.new("battle", BenchSegment.BATTLE, 1.0)
	for i in 99:
		segment.add_frame(10_000, false)
	segment.add_frame(110_000, true)  # one 110 ms hitch among 10 ms frames
	segment.add_ticks(PackedInt64Array([2000, 4000, 6000, 8000]))
	segment.dropped_ticks = 2
	var row := segment.summary()
	assert_eq(row["frames"], 100, "frames")
	assert_near(DataConvert.to_float(row["seconds"]), 1.1, 0.0001, "seconds")
	assert_near(DataConvert.to_float(row["fps"]), 100.0 / 1.1, 0.01, "fps over the window")
	assert_near(DataConvert.to_float(row["fps_1pct_low"]), 1000.0 / 110.0, 0.01, "1% low")
	assert_near(DataConvert.to_float(row["frame_p50_ms"]), 10.0, 0.001, "p50")
	assert_near(DataConvert.to_float(row["frame_p99_ms"]), 10.0, 0.001, "p99 (nearest rank)")
	assert_near(DataConvert.to_float(row["frame_max_ms"]), 110.0, 0.001, "max")
	assert_eq(row["frames_over_33ms"], 1, "over 33 ms")
	assert_eq(row["frames_over_100ms"], 1, "over 100 ms")
	assert_eq(row["held_frames"], 1, "held")
	assert_eq(row["ticks"], 4, "ticks")
	assert_near(DataConvert.to_float(row["tick_mean_ms"]), 5.0, 0.001, "tick mean")
	assert_near(DataConvert.to_float(row["tick_p95_ms"]), 8.0, 0.001, "tick p95")
	assert_eq(row["dropped_ticks"], 2, "dropped")
	var empty := BenchSegment.new("x", BenchSegment.OTHER, 1.0).summary()
	assert_eq(empty["fps"], 0.0, "an empty window has no rate")


func test_report_files_keep_one_column_order() -> void:
	var report := BenchReport.new()
	report.label = "B"
	report.run = 2
	report.meta = {"label": "B", "run": 2, "gpu": "Radeon, RX 9070", "debug_build": false}
	var segment := BenchSegment.new("battle", BenchSegment.BATTLE, 1.0)
	segment.add_frame(5000, false)
	segment.add_ticks(PackedInt64Array([1500]))
	segment.notes["sim_path"] = SimPathProbe.MIXED
	var csv := report.segments_csv([segment.summary()]).strip_edges().split("\n")
	assert_eq(csv[0], ",".join(BenchReport.COLUMNS), "header")
	var cells := _csv_cells(csv[1])
	assert_eq(cells.size(), BenchReport.COLUMNS.size(), "one cell per column")
	assert_eq(cells[BenchReport.COLUMNS.find("gpu")], "Radeon, RX 9070", "quoted comma")
	assert_eq(cells[BenchReport.COLUMNS.find("debug_build")], "0", "bool as 0/1")
	assert_eq(cells[BenchReport.COLUMNS.find("sim_path")], "mixed", "notes")
	var frames := report.frames_csv([segment]).strip_edges().split("\n")
	assert_eq(frames[1], "B,2,battle,battle,0,5.000,0", "a frame row")
	var ticks := report.ticks_csv([segment]).strip_edges().split("\n")
	assert_eq(ticks[1], "B,2,battle,battle,1.500", "a tick row")


func test_bench_arguments() -> void:
	var args := BenchRun.arguments(
		PackedStringArray(["--bench=C:/b/s.json", "--bench-label=A", "--screenshot-clean", "x"])
	)
	assert_eq(args, {"bench": "C:/b/s.json", "bench-label": "A"}, "only --bench* options")
	assert_eq(BenchRun.arguments(PackedStringArray()), {}, "none: no run")


func test_a_players_folder_is_refused() -> void:
	var folder := "user://bench-guard-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(folder)
	_touch(folder.path_join("achievements.json"))
	assert_eq(BenchRun.player_files(folder).size(), 0, "a fresh folder")
	var names: Array[String] = [
		"game-options.json", "black-day-profile-default.json", "battle-save-story-a.json"
	]
	for name in names:
		_touch(folder.path_join(name))
		assert_true(name in BenchRun.player_files(folder), name)
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)


func test_the_simulation_path_verdict() -> void:
	var start := {"world": 7, "separation": false, "batch": false, "search": false}
	var plain := SimPathProbe.verdict(start, start)
	assert_eq(plain["sim_path"], SimPathProbe.GDSCRIPT, "nothing native")
	var separating := {"world": 7, "separation": true, "batch": false, "search": false}
	var mixed := SimPathProbe.verdict(separating, separating)
	assert_eq(mixed["sim_path"], SimPathProbe.MIXED, "native separation, GDScript rest")
	assert_eq(mixed["sim_separation"], SimPathProbe.CPP, "separation in C++")
	var first := {"world": 7, "batch": true, "batch_stepped": 10, "batch_handed_back": 1}
	var last := {"world": 7, "batch": true, "batch_stepped": 50, "batch_handed_back": 4}
	var batch := SimPathProbe.verdict(first, last)
	assert_eq(batch["sim_soldiers"], SimPathProbe.MIXED, "kernel plus UnitAI")
	assert_eq(batch["sim_batch_stepped"], 40, "work in the window only")
	assert_eq(batch["sim_batch_handed_back"], 3, "handed back in the window")
	var idle := SimPathProbe.verdict(last, last)
	assert_eq(idle["sim_soldiers"], SimPathProbe.GDSCRIPT, "a batch that did no work")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, Rect2(-500, -500, 1000, 1000))
	var sample := SimPathProbe.sample(world)
	assert_eq(sample["separation"], world.native != null, "reads the world")
	assert_eq(sample["tick"], 0, "tick")


func _touch(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{}")
	file.close()


func _csv_cells(line: String) -> PackedStringArray:
	var cells := PackedStringArray()
	var current := ""
	var quoted := false
	for character in line:
		if character == '"':
			quoted = not quoted
		elif character == "," and not quoted:
			cells.append(current)
			current = ""
		else:
			current += character
	cells.append(current)
	return cells


func test_batched_ticks_stop_at_the_boundary_and_finish_after_it_moves() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, Rect2(-500, -500, 1000, 1000))
	var runner := SimRunner.new(world, false)
	runner.schedule(5)
	runner.start_due(3)
	assert_eq(world.tick, 3, "the batch ends at the sampling boundary")
	assert_eq(runner.backlog(), 2, "due ticks survive the phase switch")
	runner.start_due(3)
	assert_eq(world.tick, 3, "an unchanged boundary still holds")
	runner.start_due()
	assert_eq(world.tick, 5, "uncapped playback uses the remainder")
	assert_eq(runner.backlog(), 0, "no due ticks remain")
