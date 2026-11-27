extends TestCase


func test_whole_ticks_and_remainder() -> void:
	var ticker := FixedTicker.new(20)
	assert_eq(ticker.advance(0.12), 2, "0.12s at 20Hz")
	assert_near(ticker.get_alpha(), 0.4, 0.001, "alpha")


func test_pause_and_time_scale() -> void:
	var ticker := FixedTicker.new(20)
	ticker.paused = true
	assert_eq(ticker.advance(1.0), 0, "paused")
	ticker.paused = false
	ticker.time_scale = 3.0
	assert_eq(ticker.advance(0.05), 3, "x3 speed")


func test_spiral_of_death_is_capped() -> void:
	var ticker := FixedTicker.new(20)
	assert_eq(ticker.advance(10.0), FixedTicker.MAX_TICKS_PER_FRAME, "capped")
	assert_true(ticker.get_alpha() < 1.0, "backlog dropped")
	assert_eq(ticker.advance(0.0), 0, "no hidden backlog")


## The sandbox loop: join last frame's ticks, advance the clock, draw, then run the new ticks
## in the background. The drawn moment (last tick run - 1 + alpha) must only move forward and
## by about the frame time; with get_alpha() it jumped back on every frame that queued a tick.
func test_drawn_time_moves_forward_smoothly() -> void:
	var cases: Array[Array] = [
		[1.0 / 60.0, 1.0],
		[1.0 / 144.0, 1.0],
		[1.0 / 60.0, 3.0],
		[1.0 / 30.0, 2.0],
		[1.0 / 47.0, 1.0],
	]
	for case in cases:
		var delta: float = case[0]
		var ticker := FixedTicker.new(20)
		ticker.time_scale = case[1]
		var ticks_run := 0
		var queued := 0
		var shown := -INF
		var worst_step := 0.0
		var expected := delta * 20.0 * ticker.time_scale
		for frame in 240:
			ticks_run += queued  # collect(): the previous job has finished
			var jitter := delta * (0.8 if frame % 7 == 3 else 1.0)
			queued = ticker.advance(jitter)
			var drawn := float(ticks_run) - 1.0 + ticker.drawn_alpha
			if frame > 2:
				assert_true(drawn >= shown, "time went back at frame %d (%s)" % [frame, case])
				worst_step = maxf(worst_step, absf((drawn - shown) - expected))
			shown = drawn
		assert_true(worst_step < expected * 0.5 + 0.001, "uneven steps %s: %s" % [case, worst_step])


func test_drawn_alpha_lags_one_frame_and_survives_pause() -> void:
	var ticker := FixedTicker.new(20)
	ticker.advance(0.03)
	assert_near(ticker.drawn_alpha, 0.0, 0.001, "first frame draws the spawn tick")
	assert_near(ticker.get_alpha(), 0.6, 0.001)
	ticker.advance(0.03)
	assert_near(ticker.drawn_alpha, 0.6, 0.001, "drawn share is the one before advancing")
	ticker.paused = true
	ticker.advance(1.0)
	assert_near(ticker.drawn_alpha, 0.2, 0.001, "paused: picture holds still")
	ticker.advance(1.0)
	assert_near(ticker.drawn_alpha, 0.2, 0.001)
