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
