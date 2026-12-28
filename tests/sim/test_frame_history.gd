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
	for i in range(1, 341):
		history.observe(i * FrameHistory.BUCKET_USEC)
	var snapshot := history.snapshot(340 * FrameHistory.BUCKET_USEC)
	var samples: Array = snapshot["samples"]
	assert_eq(samples.size(), 300)
	var oldest: Dictionary = samples[0]
	assert_eq(oldest.get("seconds_ago"), 299.0)
	samples.clear()
	assert_eq(history.snapshot(340 * FrameHistory.BUCKET_USEC).get("average_fps"), 1.0)
	var expired: Array = history.snapshot(641 * FrameHistory.BUCKET_USEC)["samples"]
	assert_true(expired.is_empty())


func test_samples_split_render_cpu_gpu_and_simulation_ticks() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.observe_render_times(4.0, 10.0)
	history.observe_render_times(6.0, 30.0)
	history.observe_render_times(0.0, 0.0)  # nothing measured yet: not a frame
	history.observe_job(2, 20_000)
	history.observe_job(1, 40_000)
	history.observe_job(0, 99_000)  # no tick ran
	history.observe(1_000_000)
	history.observe_render_times(8.0, 0.0)  # a renderer without GPU timers
	history.observe(2_000_000)
	var snapshot := history.snapshot(2_000_000)
	var samples: Array = snapshot["samples"]
	var first: Dictionary = samples[0]
	assert_eq(first.get("render_cpu_ms"), 5.0)
	assert_eq(first.get("render_gpu_ms"), 20.0)
	assert_eq(first.get("render_gpu_max_ms"), 30.0)
	assert_eq(first.get("ticks_per_second"), 3.0)
	assert_eq(first.get("tick_ms"), 20.0)
	assert_eq(first.get("tick_max_ms"), 40.0)
	var second: Dictionary = samples[1]
	assert_eq(second.get("render_cpu_ms"), 8.0)
	assert_false(second.has("render_gpu_ms"), "an unmeasured GPU is not reported as zero")
	assert_false(second.has("tick_ms"), "a second without ticks has no tick cost")
	assert_eq(snapshot.get("render_cpu_ms"), 6.0)
	assert_eq(snapshot.get("render_gpu_ms"), 20.0)
	assert_eq(snapshot.get("render_gpu_max_ms"), 30.0)
	assert_eq(snapshot.get("ticks_per_second"), 1.5)
	assert_eq(snapshot.get("tick_max_ms"), 40.0)


func test_runner_jobs_are_counted_once() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(406, 1, 0))
	var runner := SimRunner.new(world, false)
	var history := FrameHistory.new()
	history.observe(0)
	history.observe_runner(runner)
	runner.start(3)
	runner.collect()
	history.observe_runner(runner)
	history.observe_runner(runner)
	history.observe(1_000_000)
	var sample: Dictionary = (history.snapshot(1_000_000)["samples"] as Array)[0]
	assert_eq(sample.get("ticks_per_second"), 3.0)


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
		if OS.has_feature("android"):
			var android: Dictionary = perf["android"]
			assert_eq(DataConvert.to_int(android.get("configured_frame_ceiling"), -1), 0)
			assert_eq(android.get("ground_detail"), 0.75)
			assert_eq(android.get("display_server"), DisplayServer.get_name())
		else:
			assert_false(perf.has("android"), "Desktop report format is unchanged")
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


func test_android_f9_keeps_configured_ceiling_separate_from_engine_and_hardware() -> void:
	var options := GameOptions.new()
	options.apply({"android_frame_limit": 1, "android_ground_detail": 2, "frame_limit": 4})
	var capture := BattleReview.android_performance(options, true)
	assert_eq(capture.get("configured_frame_ceiling"), 30)
	assert_eq(capture.get("frame_ceiling"), Engine.max_fps)
	assert_eq(capture.get("ground_detail"), 0.5)
	assert_eq(capture.get("native_separation"), true)
	assert_eq(capture.get("debug_build"), OS.is_debug_build())
	assert_eq(capture.get("display_server"), DisplayServer.get_name())
	assert_eq(capture.get("engine_version"), str(Engine.get_version_info().get("string", "")))
	if DisplayServer.get_name() == "headless":
		assert_eq(capture.get("display_hz"), null, "A headless report cannot measure refresh")
		for key: String in ["gpu", "gpu_vendor", "gpu_api", "rendering_driver"]:
			assert_eq(capture.get(key), "", "No active graphics hardware in a headless report")
	else:
		assert_eq(
			capture.get("rendering_driver"), RenderingServer.get_current_rendering_driver_name()
		)
		assert_eq(capture.get("gpu_vendor"), RenderingServer.get_video_adapter_vendor())
		assert_eq(capture.get("gpu_api"), RenderingServer.get_video_adapter_api_version())


func test_hitch_before_f9_and_frame_percentiles() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	for i in range(1, 99):
		history.observe(i * 7000)
	history.observe(750_000)
	var partial: Dictionary = history.snapshot(751_000)["partial"]
	assert_eq(partial.get("max_frame_ms"), 64.0)
	assert_eq(partial.get("frames_over_33ms"), 1)
	history.observe(1_000_000)
	var report := history.snapshot(1_010_000)
	var rows: Array = report.samples
	var row: Dictionary = rows[0]
	assert_eq(row.get("frame_p95_ms"), 7.0)
	assert_eq(row.get("frame_p99_ms"), 64.0)
	assert_eq(row.get("frames_over_100ms"), 1)
	assert_eq(row.get("max_frame_ms"), 250.0)
	assert_false(report.has("partial"))


func test_job_costs_and_mixed_days_survive_runner_change() -> void:
	var history := FrameHistory.new()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	history.observe(0)
	for day: int in [1, 2]:
		var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(406, 1, 0))
		var runner := SimRunner.new(world)
		runner.measure_phases = true
		runner.start(2)
		runner.collect()
		runner.last_ticks_usec = PackedInt64Array([5000, 35000])
		runner.last_job_usec = 40_000
		runner.last_queue_usec = 800
		runner.last_after_job_usec = 2200
		history.observe_runner(runner)
		history.observe_runner(runner)
		history.scene(world, "attack" if day == 1 else "morning", day, 1.0)
		history.view(0.75, Vector2(1600, 900), 45, 88, day == 1)
		history.scheduling(5, 1)
		history.observe(day * 500_000)
	var report := history.snapshot(1_000_000)
	var row: Dictionary = (report.samples as Array)[0]
	assert_eq(row.get("ticks"), 4)
	assert_eq(row.get("jobs"), 2)
	assert_eq(row.get("mixed"), true)
	assert_eq(row.get("day_end"), 2)
	assert_eq(row.get("held_frames"), 1)
	assert_eq(row.get("dropped_ticks"), 2)
	assert_eq(row.get("backlog_max"), 5)
	assert_eq(row.get("tick_p95_ms"), 35.0)
	assert_eq(report.get("tick_max_ms"), 35.0)
	assert_eq(report.get("tick_ms"), 20.0)
	assert_near(DataConvert.to_float(row.get("after_job_ms")), 2.2)
	assert_near(DataConvert.to_float(row.get("worker_queue_ms")), 0.8)
	var phases: Dictionary = row.tick_phases_ms
	assert_true(phases.has("unit_ai"))


func test_long_session_fits_f9_and_relay_and_replay_still_loads() -> void:
	var history := FrameHistory.new()
	var replay := BattleSetup.commander_replay(432, 1, 0)
	var world := BattleSetup.from_replay(load_db(), replay)
	history.observe(0)
	for second in 370:
		history.scene(world, "defense", 2, 1.0)
		history.view(1.0, Vector2(1920, 1080), 100, 25, false)
		for i in range(1, 101):
			history.observe_render_times(1.2, 0.8)
			if i % 5 == 0:
				history.observe_job(1, 4000, PackedInt64Array([4000]))
			history.observe(second * 1_000_000 + i * 10_000)
	var perf := history.snapshot(370_000_000)
	assert_eq(perf.window_seconds, 300)
	assert_eq(perf.ticks_per_second, 20.0)
	var path := BugReport.save(replay, 0, [], "", {}, perf)
	var bundle := ReportBundle.build(path)
	var packed := ReportBundle.pack(bundle)
	assert_true(packed.size() > 0 and packed.size() <= ReportBundle.MAX_PACKED_BYTES)
	var data: Dictionary = bundle.report
	var saved: Dictionary = data.performance
	var samples: Array = saved.samples
	assert_eq(samples.size(), 300)
	assert_eq(BugReport.load_replay(path).rng_seed, 432)


func test_span_totals_include_regular_frames_and_reconcile_missing_draws() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.mark(FrameHistory.Stage.HUD, 10)
	history.pre_draw(15)
	history.post_draw(45)
	history.observe(100)
	history.mark(FrameHistory.Stage.HELD, 125)
	history.pre_draw(150)
	history.post_draw(180)
	history.observe(200)
	history.mark(FrameHistory.Stage.CAMPAIGN, 225)
	history.pre_draw(400)
	history.observe(1_000_000)
	var row: Dictionary = (history.snapshot(1_000_000).samples as Array)[0]
	var spans: Dictionary = row.frame_spans
	assert_eq(spans.measured_us, 60)
	assert_eq(spans.valid, 2)
	assert_eq(spans.missing, 1)
	assert_eq(spans.to_pre_draw_us, 30)
	assert_eq(spans.draw_span_us, 60)
	assert_near(DataConvert.to_float(spans.draw_span_p95_ms), 0.03)
	assert_near(DataConvert.to_float(spans.to_pre_draw_p99_ms), 0.025)
	assert_eq(spans.after_draw_us, 75)
	assert_eq(spans.unattributed_us, 999775)
	var worst: Dictionary = row.worst_frame
	assert_false(worst.has("to_pre_draw_ms"))


func test_bad_signal_pairs_are_missing_not_zero_or_negative() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.pre_draw(2)
	history.post_draw(1)
	history.observe(10)
	history.pre_draw(11)
	history.post_draw(21)
	history.observe(20)
	history.pre_draw(22)
	history.pre_draw(23)
	history.post_draw(24)
	history.observe(30)
	history.post_draw(32)
	history.pre_draw(33)
	history.post_draw(34)
	history.observe(40)
	var row: Dictionary = history.snapshot(40).partial
	var spans: Dictionary = row.frame_spans
	assert_eq(spans.valid, 0)
	assert_eq(spans.missing, 4)
	assert_eq(spans.unattributed_us, 40)
	assert_false(spans.has("draw_span_us"))


func test_age_uses_completed_generation_and_excludes_pause_and_replacement() -> void:
	var history := FrameHistory.new()
	var db := load_db()
	var replay := BattleSetup.commander_replay(712, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	runner.start(1)
	runner.collect()
	runner.last_finished_usec = 500
	history.observe(1000)
	history.observe_runner(runner)
	history.scene(world, "defense", 1, 1.0)
	history.mark(FrameHistory.Stage.FEEDBACK, 2500)
	history.observe(3000)
	history.view(1.0, Vector2.ONE, 0, 0, true)
	history.mark(FrameHistory.Stage.HELD, 4500)
	history.observe(5000)
	history.scene(world, "paused", 1, 1.0)
	history.view(1.0, Vector2.ONE, 0, 0, false)
	history.observe(6000)
	history.scene(world, "defense", 1, 1.0)
	history.observe(7000)
	runner.start(1)
	runner.collect()
	runner.last_finished_usec = 6500
	history.observe_runner(runner)
	var replacement := BattleSetup.from_replay(db, replay)
	replacement.step()
	replacement.step()
	history.scene(replacement, "defense", 1, 1.0)
	history.observe(8000)
	var row: Dictionary = history.snapshot(8000).partial
	assert_eq(row.snapshot_age_samples, 2)
	assert_near(DataConvert.to_float(row.snapshot_age_ms), 3.0)
	assert_eq(row.snapshot_age_p95_ms, 4.0)
	assert_eq(row.world_generation_end, 2)
	assert_eq(row.mixed, true)


func test_hold_run_continues_across_buckets_and_resets_on_collection() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	history.view(1.0, Vector2.ONE, 0, 0, true)
	history.observe(600000)
	history.observe(1000000)
	history.observe(1500000)
	history.view(1.0, Vector2.ONE, 0, 0, false)
	history.observe(2000000)
	history.view(1.0, Vector2.ONE, 0, 0, true)
	history.observe(2500000)
	var snap := history.snapshot(2500000)
	var rows: Array = snap.samples
	var first: Dictionary = rows[0]
	var second: Dictionary = rows[1]
	var partial: Dictionary = snap.partial
	assert_eq(first.held_streak_max, 2)
	assert_eq(second.held_streak_max, 3)
	assert_eq(partial.held_streak_max, 1)
	assert_eq(partial.snapshot_age_samples, 0)
	assert_false(partial.has("snapshot_age_ms"))


func test_large_bucket_keeps_totals_without_truncated_percentiles() -> void:
	var history := FrameHistory.new()
	history.observe(0)
	for i in FrameHistory.MAX_TIMINGS + 1:
		history.pre_draw(i * 10 + 1)
		history.post_draw(i * 10 + 3)
		history.observe((i + 1) * 10)
	var row: Dictionary = history.snapshot(50000).partial
	var spans: Dictionary = row.frame_spans
	assert_eq(spans.valid, FrameHistory.MAX_TIMINGS + 1)
	assert_false(row.has("frame_p99_ms"))
	assert_false(spans.has("draw_span_p95_ms"))
	assert_eq(spans.draw_span_us, 2 * (FrameHistory.MAX_TIMINGS + 1))


func test_deferred_order_is_counted_once_after_collect() -> void:
	var history := FrameHistory.new()
	var world := BattleSetup.from_replay(load_db(), BattleSetup.commander_replay(712, 1, 0))
	var runner := SimRunner.new(world)
	runner.measure_phases = true
	history.observe(0)
	runner.start(1)
	var queued := runner.queue_command(SiegeCommand.create(2, SiegeCommand.Action.REPAIR))
	runner.collect()
	assert_true(queued)
	assert_true(runner.last_finished_usec > 0)
	history.observe_runner(runner)
	history.observe_runner(runner)
	history.observe(1000)
	var row: Dictionary = history.snapshot(1000).partial
	assert_eq(row.deferred_orders, 1)
	assert_eq(row.jobs, 1)
