extends TestCase


func test_reports_fps_and_hitches_from_wall_clock() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	for i in range(1, 51):
		history.observe(i * 20_000)
	var partial := history.snapshot(1_500_000)
	assert_eq(partial.get("average_fps"), 50.0)
	history.observe(2_500_000)
	var snapshot := history.snapshot(2_500_000)
	var samples: Array = snapshot["samples"]
	assert_eq(samples.size(), 2)
	var first: Dictionary = samples[0]
	var second: Dictionary = samples[1]
	assert_eq(first.get("seconds_ago"), 1.5)
	assert_eq(first.get("fps"), 50.0)
	assert_eq(second.get("duration_ms"), 1500.0)
	assert_eq(second.get("max_frame_ms"), 1500.0)
	assert_eq(second.get("fps"), 0.67)
	assert_near(DataConvert.to_float(snapshot.get("average_fps")), 20.4)
	assert_eq(snapshot.get("min_sample_fps"), 0.67)
	assert_eq(snapshot.get("max_sample_fps"), 50.0)


func test_history_is_bounded_and_expired_samples_are_not_reported() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.observe(0)
	assert_false(history.snapshot(0).has("average_fps"))
	for i in range(1, 41):
		history.observe(i * FrameHistory.BUCKET_USEC)
	var snapshot := history.snapshot(40 * FrameHistory.BUCKET_USEC)
	var samples: Array = snapshot["samples"]
	assert_eq(samples.size(), 30)
	var oldest: Dictionary = samples[0]
	assert_eq(oldest.get("seconds_ago"), 29.0)
	samples.clear()
	assert_eq(history.snapshot(40 * FrameHistory.BUCKET_USEC).get("average_fps"), 1.0)
	var expired: Array = history.snapshot(71 * FrameHistory.BUCKET_USEC)["samples"]
	assert_true(expired.is_empty())


func test_bug_report_serializes_history_without_changing_replay() -> void:
	var replay := BattleSetup.commander_replay(404, 1, 0)
	var history := FrameHistory.new()
	history.observe(0)
	history.observe(1_000_000)
	var report := BugReport.save(replay, 9, [], "", {}, history.snapshot(1_500_000))
	assert_false(report.is_empty())
	var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(report))
	var perf: Dictionary = data["performance"]
	var samples: Array = perf["samples"]
	var sample: Dictionary = samples[0]
	assert_eq(sample.get("seconds_ago"), 0.5)
	assert_eq(perf.get("average_fps"), 1.0)
	assert_eq(BugReport.load_replay(report).rng_seed, 404)


func test_memory_parser_counts_only_resident_and_peak_bytes() -> void:
	var memory := MemorySnapshot.parse_proc_status(
		"VmSize:\t9000 kB\nVmRSS:\t2048 kB\nVmHWM:\t3072 kB\n"
	)
	assert_eq(memory.get("process_ram_bytes"), 2_097_152)
	assert_eq(memory.get("process_ram_peak_bytes"), 3_145_728)
	assert_eq(memory.size(), 2)
	assert_eq(MemorySnapshot.parse_proc_status("VmRSS: 0 kB\nVmHWM: unsupported kB\n"), {})


func test_battle_report_includes_memory_even_without_frame_history() -> void:
	var replay := BattleSetup.commander_replay(405, 1, 0)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, replay)
	var review := BattleReview.new(db)
	review.report(world, replay, GameOptions.new(), [])
	var paths := DirAccess.get_files_at(BugReport.REPORT_DIR)
	var found := false
	for path in paths:
		if not path.ends_with("_seed405_t0.json"):
			continue
		found = true
		var file := BugReport.REPORT_DIR.path_join(path)
		var data: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(file))
		var perf: Dictionary = data["performance"]
		var memory: Dictionary = perf["memory"]
		assert_false(perf.has("samples"))
		assert_eq(memory.get("renderer_vram_bytes"), null)
		if OS.get_name() == "Linux":
			assert_true(DataConvert.to_int(memory.get("process_ram_bytes")) > 0)
		elif OS.get_name() == "Windows":
			var has_diagnostics := ClassDB.class_exists(&"NativeDiagnostics")
			if OS.get_environment("BLACK_DAY_REQUIRE_WINDOWS_RAM") == "1":
				assert_true(has_diagnostics, "the rebuilt DLL must provide NativeDiagnostics")
			if has_diagnostics:
				assert_eq(memory.get("ram_source"), "windows_working_set")
				var resident := DataConvert.to_int(memory.get("process_ram_bytes"))
				assert_true(resident > 0)
				assert_true(DataConvert.to_int(memory.get("process_ram_peak_bytes")) >= resident)
			else:
				assert_eq(memory.get("ram_source"), "unavailable")
				assert_eq(memory.get("process_ram_bytes"), null)
		assert_eq(BugReport.load_replay(file).rng_seed, 405)
	assert_true(found)
