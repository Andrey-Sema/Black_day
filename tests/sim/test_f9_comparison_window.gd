extends TestCase


func _run(move_camera: bool, slow: bool) -> Dictionary:
	var h := FrameHistory.new()
	var world := SimWorld.new(GameDB.new(), 1, Rect2(0, 0, 1600, 900))
	var step := 40_000 if slow else 20_000
	h.observe(0)
	for i in range(1, floori(10000000.0 / step) + 1):
		var offset := Vector2.ONE if move_camera and i > 300 else Vector2.ZERO
		h.scene(world, "defense", 1, 1.0)
		h.view(1.0, Vector2(1920, 1080), 100, -1, false, offset)
		if i % 3 == 0:
			world.tick += 1
			h.observe_job(1, 500, PackedInt64Array([250]))
		h.observe(i * step)
	return h.ab_window(10_000_000)


func test_stable_frame_window_has_real_1_percent_low_and_no_fake_gpu_samples() -> void:
	var out := _run(false, false)
	assert_false(out.has("reason"))
	assert_eq(out.get("frames"), 500)
	assert_eq(out.get("slowest_one_percent_frames"), 5)
	assert_eq(out.get("fps"), 50.0)
	assert_eq(out.get("one_percent_low_fps"), 50.0)
	assert_eq(out.get("frame_p99_ms"), 20.0)
	assert_eq(out.get("sim_tick_ms"), 0.25)
	assert_false(out.has("draw_calls"))
	assert_false(out.has("render_gpu_ms"))


func test_camera_changes_and_small_samples_are_rejected() -> void:
	assert_eq(_run(true, false).get("reason"), "camera_moved")
	assert_eq(_run(false, true).get("reason"), "insufficient_frames_or_ticks")
	assert_eq(FrameHistory.new().ab_window(0).get("reason"), "not_enough_seconds")


func test_slowest_one_percent_is_not_the_one_second_fps_minimum() -> void:
	var h := FrameHistory.new()
	var world := SimWorld.new(GameDB.new(), 1, Rect2(0, 0, 1600, 900))
	var t := 0
	h.observe(t)
	for i in range(1, 501):
		h.scene(world, "defense", 1, 1.0)
		h.view(1.0, Vector2(1920, 1080), 100, 400, false, Vector2.ZERO)
		if i % 50 == 0:
			world.tick += 1
			h.observe_job(1, 500, PackedInt64Array([250]))
			t += 118_000
		else:
			t += 18_000
		h.observe(t)
	var out := h.ab_window(t)
	assert_eq(out.get("frames"), 500)
	assert_eq(out.get("fps"), 50.0)
	assert_near(DataConvert.to_float(out.get("one_percent_low_fps")), 1000.0 / 118.0)
	assert_eq(out.get("frame_p95_ms"), 18.0)
	assert_eq(out.get("frame_p99_ms"), 118.0)
	assert_eq(out.get("draw_calls"), 400.0)
