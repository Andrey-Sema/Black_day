extends TestCase


func test_drift_seeds_survive_camera_changes_but_not_season_changes() -> void:
	var life := FieldLife.new()
	life.season = "summer"
	var summer := life._drift_tile(-7919)
	assert_eq(summer.main.size(), 6)
	assert_eq(summer.extra.size(), 3)
	var another := life._drift_tile(7919)
	assert_true(another != summer)
	assert_true(life._drift_tile(-7919) == summer)
	life.season = "ash"
	var ash := life._drift_tile(-7919)
	assert_true(ash != summer)
	assert_eq(ash.main.size(), 14)
	assert_eq(ash.extra.size(), 4)
	life.season = "autumn"
	var autumn := life._drift_tile(-7919)
	assert_eq(autumn.main.size(), 16)
	assert_eq(autumn.extra.size(), 0)
	life.season = "summer"
	assert_eq(summer.main[0].base, life._drift_tile(-7919).main[0].base)
	life.free()


func test_drift_tile_cache_is_bounded_and_uncached_seeds_are_identical() -> void:
	var life := FieldLife.new()
	for cell in FieldLife.DRIFT_CACHE_LIMIT + 4:
		life._drift_tile(cell)
	assert_eq(life._drift_cache.size(), FieldLife.DRIFT_CACHE_LIMIT)
	var last := FieldLife.DRIFT_CACHE_LIMIT + 3
	var from_overflow := life._drift_tile(last)
	assert_false(life._drift_cache.has(last))
	var fresh := FieldLife.new()
	var cached := fresh._drift_tile(last)
	for i in cached.main.size():
		assert_eq(cached.main[i].base, from_overflow.main[i].base)
		assert_eq(cached.main[i].velocity, from_overflow.main[i].velocity)
		assert_eq(cached.main[i].offset, from_overflow.main[i].offset)
	life.free()
	fresh.free()
