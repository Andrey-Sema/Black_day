extends TestCase
## The field's and the countryside's life keep what does not change between drawings (0.26.2,
## docs/performance/FRAME_GAP.md): the drift's seeds per tile and season, each bird's phase,
## side and place in its flock, the countryside's moving parts, herds and circling birds. What
## is kept must equal what is worked out afresh, and be worked out again when it changes.


func test_drift_seeds_survive_camera_changes_but_not_season_changes() -> void:
	var drift := FieldDrift.new()
	drift.season = "summer"
	var summer := drift.tile(-7919)
	assert_eq(summer.main.size(), 6)
	assert_eq(summer.extra.size(), 3)
	assert_true(drift.tile(7919) != summer)
	assert_true(drift.tile(-7919) == summer, "the same tile keeps its seeds")
	drift.season = "ash"
	var ash := drift.tile(-7919)
	assert_true(ash != summer, "a new season works the seeds out anew")
	assert_eq(ash.main.size(), 14)
	assert_eq(ash.extra.size(), 4)
	drift.season = "autumn"
	var autumn := drift.tile(-7919)
	assert_eq(autumn.main.size(), 16)
	assert_eq(autumn.extra.size(), 0)
	drift.season = "summer"
	var again := drift.tile(-7919)
	for k in summer.main.size():
		assert_eq(again.main[k].base, summer.main[k].base)
		assert_eq(again.main[k].velocity, summer.main[k].velocity)
	for k in summer.extra.size():
		assert_eq(again.extra[k].spin, summer.extra[k].spin)
		assert_eq(again.extra[k].tint, summer.extra[k].tint)


func test_drift_cache_is_bounded_and_kept_seeds_equal_fresh_ones() -> void:
	for season: String in ["summer", "autumn", "ash"]:
		var drift := FieldDrift.new()
		drift.season = season
		for cell in FieldDrift.CACHE_LIMIT + 4:
			drift.tile(cell * 7919)
		assert_eq(drift._cache.size(), FieldDrift.CACHE_LIMIT)
		var last := (FieldDrift.CACHE_LIMIT + 3) * 7919
		var overflow := drift.tile(last)
		assert_false(drift._cache.has(last))
		var fresh := FieldDrift.new()
		fresh.season = season
		var kept := fresh.tile(last)
		assert_true(fresh._cache.has(last))
		for pair: Array in [[kept.main, overflow.main], [kept.extra, overflow.extra]]:
			var a: Array[FieldDrift.DriftSeed] = pair[0]
			var b: Array[FieldDrift.DriftSeed] = pair[1]
			assert_eq(a.size(), b.size())
			for k in a.size():
				var x := a[k]
				var y := b[k]
				for value: Array in [
					[x.base, y.base],
					[x.velocity, y.velocity],
					[x.offset, y.offset],
					[x.sway, y.sway],
					[x.spin, y.spin],
					[x.radius, y.radius],
					[x.tint, y.tint],
				]:
					assert_eq(value[0], value[1], "%s seed %d" % [season, k])


func test_drift_draws_nothing_in_winter_or_on_summer_nights() -> void:
	var drift := FieldDrift.new()
	var view := Rect2(-400.0, -300.0, 1600.0, 900.0)
	drift.season = "winter"
	drift.draw(null, view)
	drift.season = "summer"
	drift.night = true
	drift.draw(null, view)
	assert_eq(drift._cache.size(), 0, "nothing to draw, nothing worked out")


func test_culling_margins_cover_what_is_drawn_round_the_tested_point() -> void:
	# A drift particle is tested at its centre and drawn at most this far from it: a leaf
	# (2.6 px line stretched 1.3), an ember (5 px sway and 1.2 px spark) or an ash flake.
	var widest := maxf(2.6 * 1.3, 5.2)
	var drift := FieldDrift.new()
	drift.season = "ash"
	for cell in 64:
		for flake in drift.tile(cell).main:
			widest = maxf(widest, flake.radius)
	assert_true(
		FieldDrift.REACH >= widest, "drift reach %.1f, widest %.1f" % [FieldDrift.REACH, widest]
	)
	# A circling bird is a 1.3 px stroke 4.2 px out and 2.6 px up from its point.
	var wing := Vector2(4.2, 2.6).length() + 0.65
	assert_true(CountryLife.BIRD_REACH >= wing)


func test_a_flock_keeps_its_birds_shape_until_it_lands_or_changes() -> void:
	var life := FieldLife.new()
	life.take(Rect2(0, 0, 3000, 1600), Rect2(1300, 600, 300, 300), "summer", 41)
	assert_true(life.flocks.size() >= 3)
	var flock := life.flocks[0]
	_assert_shaped(flock)
	var offsets := flock.offsets.duplicate()
	life.bird_at(flock, 0)
	assert_eq(flock.offsets, offsets, "drawing does not change it")
	# Landing after a flight: a new seed, a new shape.
	flock.flying = true
	flock.span = 1.0
	flock.since = 2.0
	life._advance(flock, 0.1)
	assert_false(flock.flying)
	_assert_shaped(flock)
	assert_true(flock.offsets != offsets)
	# A flock changed from outside is shaped again before it is drawn.
	flock.seed += 3
	flock.count += 2
	life.bird_at(flock, 0)
	_assert_shaped(flock)
	# A new field or season gives new flocks, each shaped.
	life.take(Rect2(0, 0, 4200, 2000), Rect2(1800, 700, 300, 300), "autumn", 5)
	for each in life.flocks:
		_assert_shaped(each)
	life.free()


func _assert_shaped(flock: FieldLife.Flock) -> void:
	assert_eq(flock.offsets.size(), flock.count)
	var radius := 14.0 + flock.count * 2.2
	for i in flock.count:
		var offset := Vector2(
			FieldLife._h(flock.seed, 100 + i) - 0.5, (FieldLife._h(flock.seed, 120 + i) - 0.5) * 0.6
		)
		assert_eq(flock.offsets[i], offset * radius * 2.0)
		assert_eq(flock.phases[i], FieldLife._h(flock.seed, 200 + i) * TAU)
		assert_eq(flock.facings[i], 1.0 if FieldLife._h(flock.seed, 220 + i) > 0.5 else -1.0)
		assert_eq(flock.flaps[i], 16.0 + FieldLife._h(flock.seed, 300 + i) * 5.0)


func test_countryside_life_picks_its_moving_parts_again_for_a_new_plan() -> void:
	var life := CountryLife.new()
	var plan := CountrysideLayout.Plan.new()
	var mill := CountrysideLayout.Item.new("buildings", 0, Vector2(100, 200), 1.2)
	mill.life = "sails"
	mill.anchor = Vector2(0, -40)
	var house := CountrysideLayout.Item.new("buildings", 1, Vector2(400, 260))
	house.life = "smoke"
	house.anchor = Vector2(0, -140)
	plan.items = [mill, CountrysideLayout.Item.new("trees", 0, Vector2(300, 300)), house]
	plan.herds = [Vector3(500, 400, 0), Vector3(520, 410, 1)]
	life.take(plan)
	var moving := life._moving()
	assert_eq(moving.size(), 2, "the tree does not move")
	assert_eq(moving[0].spot, Vector2(100, 160))
	assert_eq(moving[1].amount, 1.6, "a tall chimney's smoke")
	assert_true(life._moving() == moving, "kept between drawings")
	var fire := CountrysideLayout.Item.new("buildings", 2, Vector2(700, 300))
	fire.life = "fire"
	plan.items.append(fire)
	assert_eq(life._moving().size(), 3, "the plan grew: picked again")
	assert_eq(life._moving()[2].amount, CountryLife._phase(hash(fire.foot)))
	var other := CountrysideLayout.Plan.new()
	life.take(other)
	assert_true(life._moving().is_empty(), "a new plan, its own parts")
	assert_eq(life._herd_cells.size(), 0)
	life.take(plan)
	for i in plan.herds.size():
		var kind: Array = CountryLife.HERD_KINDS[roundi(plan.herds[i].z)]
		var cells := EnvironmentKit.cells("animals", "%s_stand" % kind[0])
		assert_eq(life._herd_cells[i], cells[0] if not cells.is_empty() else -1)
		assert_eq(life._herd_sizes[i], DataConvert.to_float(kind[1]))
	for b in CountryLife.BIRDS_PER_FLOCK:
		assert_eq(life._bird_phases[b], float(b) * TAU / CountryLife.BIRDS_PER_FLOCK)
		assert_eq(life._bird_radii[b], 34.0 + 10.0 * (b % 4))
	life.free()
