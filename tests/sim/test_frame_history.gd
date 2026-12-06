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
