extends TestCase
## The countryside's and the field's life redraw at most RedrawPace.MAX_RATE times a second
## (docs/performance/FRAME_GAP.md), only when something changed, and at once when the view
## moves past the last drawing.


## Redraws in [param seconds] of frames at [param fps], each up to [param jitter] us late or
## early (a fixed pattern, no generator).
func _redraws(fps: float, seconds: float, jitter: int = 0) -> int:
	var pace := RedrawPace.new()
	var count := 0
	var frames := roundi(fps * seconds)
	for i in frames:
		var wobble := jitter * ((i * 7) % 5 - 2) / 2
		count += int(pace.due(roundi(i * 1_000_000.0 / fps) + wobble))
	return count


func test_fast_screens_redraw_about_sixty_times_a_second() -> void:
	for fps: float in [120.0, 144.0, 165.0, 240.0, 250.0, 1000.0]:
		var count := _redraws(fps, 2.0)
		assert_true(count >= 118 and count <= 122, "%.0f fps: %d redraws in 2 s" % [fps, count])


func test_slow_or_jittery_screens_redraw_every_frame() -> void:
	assert_eq(_redraws(60.0, 2.0, 1500), 120, "60 Hz with frame jitter")
	assert_eq(_redraws(30.0, 2.0), 60)


func test_an_uncovered_view_redraws_at_once_and_keeps_the_schedule() -> void:
	var pace := RedrawPace.new()
	assert_true(pace.due(0))
	assert_false(pace.due(4_000), "too soon")
	for i in 200:
		assert_true(pace.due(4_000 + i * 40, true), "the view moved past the drawing")
	assert_true(pace.due(RedrawPace.INTERVAL_USEC), "the next slot is where it was")
	pace.reset()
	assert_true(pace.due(RedrawPace.INTERVAL_USEC + 10), "a new scene draws at once")


func test_field_life_rests_while_nothing_changes() -> void:
	var life := FieldLife.new()
	tree.root.add_child(life)
	life.take(Rect2(0.0, 0.0, 4000.0, 1100.0), Rect2(0.0, 0.0, 900.0, 1100.0), "summer", 7)
	life.watch(1.0, PackedVector2Array(), false)
	assert_true(life.pace(0), "the first drawing")
	life._view = life._seen()  # as if drawn
	life.watch(1.0, PackedVector2Array(), false)
	assert_false(life.pace(1_000), "a paused battle: nothing to redraw")
	life.watch(1.01, PackedVector2Array(), false)
	assert_false(life.pace(5_000), "the clock moved, but the last redraw is fresh")
	assert_true(life.pace(13_000), "its turn: it redraws")
	life._view = life._seen()
	assert_false(life.pace(20_000), "drawn and unchanged")
	life.position = Vector2(-3000.0, 0.0)  # the camera looks elsewhere
	assert_true(life.pace(21_000), "a moved view redraws at once")
	life.queue_free()
	await frames(1)


func test_country_life_rests_while_nothing_changes() -> void:
	var life := CountryLife.new()
	tree.root.add_child(life)
	life.take(CountrysideLayout.Plan.new())
	assert_true(life.set_clock(1.0, 0), "the first drawing")
	life._view = life._seen()  # as if drawn
	assert_false(life.set_clock(1.0, 1_000), "a paused battle: nothing to redraw")
	assert_false(life.set_clock(1.05, 5_000), "the clock moved, the last redraw is fresh")
	assert_true(is_equal_approx(life.seconds, 1.05), "the clock is kept even without a redraw")
	assert_true(life.set_clock(1.05, 13_000), "its turn: it redraws")
	life._view = life._seen()
	life.position = Vector2(-5000.0, 0.0)  # the camera looks elsewhere
	assert_true(life.set_clock(1.05, 21_000), "a moved view redraws at once")
	life.queue_free()
	await frames(1)


func test_a_mill_turns_while_the_battle_is_paused() -> void:
	var life := CountryLife.new()
	var plan := CountrysideLayout.Plan.new()
	var mill := CountrysideLayout.Item.new("buildings", 0, Vector2(100, 200))
	mill.life = "sails"
	plan.items = [mill]
	life.take(plan)
	assert_true(life.set_clock(5.0, 1_000_000))
	var before := life.wind
	assert_true(life.set_clock(5.0, 1_500_000), "the wind blows on")
	assert_near(life.wind - before, 0.5, 0.001)
	assert_eq(life.seconds, 5.0, "the animals wait for the battle")
	plan = CountrysideLayout.Plan.new()
	life.take(plan)
	life.set_clock(6.0, 2_000_000)
	life._view = life._seen()  # as if drawn
	assert_false(life.set_clock(6.0, 2_500_000), "nothing moves here: nothing is redrawn")
	life.free()
