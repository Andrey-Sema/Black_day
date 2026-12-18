extends TestCase


func test_f9_uses_wall_clock_and_keeps_both_generations() -> void:
	var history := FrameHistory.new()
	var flight := FrameHistory.Flight.new()
	history.flight = flight
	history.observe(100_000_000)
	history.mark(FrameHistory.Stage.TERRAIN, 100_001_000)
	history.pre_draw(100_002_000)
	history.post_draw(100_045_000)
	history.observe(100_046_000)
	flight.event(100_047_000, 1, 800, "action", {"name": "order"})
	assert_true(flight.arm(120_000_000, 1000.0))
	assert_false(flight.arm(121_000_000, 1001.0))
	flight.event(134_999_999, 2, 1, "action", {"name": "zoom_in"})
	flight.event(135_000_001, 2, 2, "action", {"name": "zoom_out"})
	assert_false(flight.due(134_999_999))
	var recording := flight.finish(135_000_001)
	assert_eq(recording["actual_after_us"], 15_000_000)
	assert_eq(recording["event_count"], 2)
	assert_eq(recording["frames_over_33ms"], 1)
	var rows: Array = recording["slowest_frames_readable"]
	var row: Dictionary = rows[0]
	assert_eq(row["frame_us"], 46_000)
	assert_eq(row["process_us"], 1000)
	assert_eq(row["to_pre_draw_us"], 1000)
	assert_eq(row["draw_signal_span_us"], 43_000)
	assert_eq(row["after_draw_us"], 1000)
	assert_eq(row["viewport_gpu_latest_us"], null)
	var compressed := Marshalls.base64_to_raw(str(recording["payload"]))
	var raw: Dictionary = JSON.parse_string(
		compressed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	)
	var events: Array = raw["events"]
	var first: Array = events[0]
	var second: Array = events[1]
	assert_eq(first[1], 1.0)
	assert_eq(second[1], 2.0)


func test_worker_gets_a_stable_window_without_resetting_live_history() -> void:
	var flight := FrameHistory.Flight.new()
	var row := PackedInt64Array()
	row.resize(FrameHistory.Flight.WIDTH)
	row[0] = 120_000_000
	row[1] = 80_000
	flight.frame(row)
	assert_true(flight.arm(120_000_000, 1000.0))
	var frozen := flight.detach_for_export()
	var worker := Thread.new()
	assert_eq(worker.start(Callable(frozen, "finish").bind(135_000_000)), OK)
	flight.event(122_000_000, 1, 2, "late_live_event", {})
	assert_true(flight.arm(130_000_000, 1010.0))
	var saved: Dictionary = worker.wait_to_finish()
	assert_eq(saved["frame_count"], 1)
	assert_eq(saved["event_count"], 0)
	var next := flight.finish(145_000_000)
	assert_eq(next["frame_count"], 1)
	assert_eq(next["event_count"], 1)
