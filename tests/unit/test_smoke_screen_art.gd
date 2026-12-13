extends TestCase
## The smoke screen is drawn as drifting billows over the circle the simulation hides
## targets in, not as a flat disc (playtest 0.26.0).


func test_the_bank_swells_holds_and_thins_out() -> void:
	assert_eq(SmokeScreenArt.thickness(0.0), 0.0, "lifted")
	assert_eq(SmokeScreenArt.thickness(-1.0), 0.0)
	var start := SmokeScreenArt.thickness(SmokeScreenArt.LIFE - 0.1)
	var full := SmokeScreenArt.thickness(SmokeScreenArt.LIFE * 0.5)
	var late := SmokeScreenArt.thickness(1.0)
	assert_near(full, 1.0, 0.0001)
	assert_true(start > 0.0 and start < full, "it swells in")
	assert_true(late > 0.0 and late < full, "it thins out")


func test_billows_cover_the_hidden_circle_and_drift_downwind() -> void:
	var center := Vector2(400.0, 300.0)
	var radius := 105.0
	var screen := BattleSpace.project(center)
	var spread := Rect2(screen, Vector2.ZERO)
	for i in SmokeScreenArt.PUFFS:
		var early := SmokeScreenArt._puff(i, center, radius, 0.0, 0.0)
		var later := SmokeScreenArt._puff(i, center, radius, 6.0, 0.0)
		var at := Vector2(early.x, early.y)
		spread = spread.expand(at)
		assert_true(early.z > radius * 0.25 and early.z < radius * 0.5, "billow size")
		assert_true(later.z > early.z, "billows grow")
		assert_true(later.x > early.x, "the wind carries them east")
		var ground := Vector2(at.x, at.y + early.z * 0.35)
		var offset := (ground - screen) / Vector2(1.0, BattleSpace.DEPTH)
		assert_true(offset.length() <= radius + 3.0, "inside the smoke's circle")
	assert_true(spread.size.x > radius, "the bank spreads across the circle")
	assert_eq(
		SmokeScreenArt._puff(3, center, radius, 2.0, 1.0),
		SmokeScreenArt._puff(3, center, radius, 2.0, 1.0)
	)
