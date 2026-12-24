extends TestCase
## The living countryside: every kit sheet is drawn from one shared atlas that matches the
## sheets, the farm animals and deer have their resting poses and running strides, animals run
## from troops and calm down again, and the farms, mills and willows bring the hamlet's new
## buildings.

const FIELD := Rect2(0.0, 0.0, 4000.0, 1100.0)


func test_every_sheet_is_drawn_from_the_shared_atlas_and_matches_its_picture() -> void:
	var atlas: Texture2D = null
	for name in EnvironmentKit.SHEETS:
		var entry := EnvironmentKit.sheet(name)
		if atlas == null:
			atlas = entry.texture
		assert_true(entry.texture == atlas, "%s draws from the shared atlas" % name)
		var own := (load(EnvironmentKit.PATH + name + ".png") as Texture2D).get_image()
		var shared := atlas.get_image()
		var block := Rect2(entry.origin, own.get_size())
		assert_true(
			Rect2(Vector2.ZERO, shared.get_size()).encloses(block), "%s fits the atlas" % name
		)
		var size := own.get_size()
		for gx in 9:
			for gy in 9:
				var at := Vector2i(size.x * gx / 9 + 3, size.y * gy / 9 + 3)
				var want := own.get_pixelv(at)
				var got := shared.get_pixelv(at + Vector2i(entry.origin))
				assert_true(
					want.is_equal_approx(got),
					"%s pixel %s: atlas %s, sheet %s (repack the atlas)" % [name, at, got, want]
				)


func test_a_cell_region_lies_where_its_sheet_sits_in_the_atlas() -> void:
	var small := EnvironmentKit.sheet("small")
	var cell := EnvironmentKit.cells("small", "bush")[0]
	var region := EnvironmentKit.region(small, cell)
	assert_true(
		Rect2(small.origin, small.texture.get_size() - small.origin).encloses(region),
		"inside the atlas, past the sheet's corner: %s" % region
	)


func test_every_animal_rests_and_runs_both_ways() -> void:
	var kit := EnvironmentKit.sheet("animals")
	assert_true(kit != null and kit.rects.size() == kit.props.size(), "the packed sheet")
	for kind: Array in CountryLife.HERD_KINDS:
		var first := EnvironmentKit.cells("animals", "%s_stand" % kind[0])
		assert_eq(first.size(), 1, "%s is baked" % kind[0])
		for i in CountryLife.POSES.size() * 2:
			var west := "_w" if i >= CountryLife.POSES.size() else ""
			var pose := CountryLife.POSES[i % CountryLife.POSES.size()]
			assert_eq(kit.props[first[0] + i], "%s_%s%s" % [kind[0], pose, west])
	assert_eq(CountryLife.HERD_KINDS[roundi(CountrysideSets.DOG)][0], "dog")
	assert_eq(CountryLife.HERD_KINDS[roundi(CountrysideSets.DEER)][0], "deer")
	assert_eq(CountryLife.HERD_KINDS[roundi(CountrysideYards.PIG)][0], "pig")
	assert_eq(CountryLife.HERD_KINDS[roundi(CountrysideYards.HEN)][0], "hen")
	assert_eq(roundi(CountrysideYards.PIG), CountryLife.YARD_KIND)


func test_a_resting_animal_changes_its_pose_and_a_running_one_strides() -> void:
	var life := CountryLife.new()
	var plan := CountrysideLayout.Plan.new()
	plan.herds = [Vector3(500, 400, 0)]
	life.take(plan)
	var resting := {}
	for step in 40:
		life.set_clock(step * 0.7)
		resting[life.pose(0) % CountryLife.POSES.size()] = true
	assert_eq(resting.size(), 3, "it stands and grazes: %s" % [resting.keys()])
	assert_false(resting.has(3) or resting.has(4), "and does not run")
	life.set_clock(100.0)
	assert_true(life.watch(PackedVector2Array([Vector2(560, 400)])))
	var strides := {}
	for step in 8:
		life.set_clock(100.0 + step * 0.1)
		strides[life.pose(0)] = true
	assert_eq(strides.size(), 2)
	assert_true(strides.has(8) and strides.has(9), "west, away from them: %s" % [strides.keys()])
	life.free()


func test_animals_run_from_nearby_troops_then_calm_down() -> void:
	var life := CountryLife.new()
	var plan := CountrysideLayout.Plan.new()
	plan.herds = [
		Vector3(500, 400, 0), Vector3(520, 410, CountrysideSets.DOG), Vector3(3000, 400, 5)
	]
	life.take(plan)
	life.set_clock(10.0)
	var start := life._animal_at(0)
	var troops := PackedVector2Array([Vector2(450, 400)])
	assert_true(life.watch(troops), "the troops send them running")
	assert_true(life.running(0))
	assert_true(life.running(1), "the dog too")
	assert_false(life.running(2), "the deer far off keeps grazing")
	life.set_clock(10.5)
	assert_false(life.watch(troops), "looked at once a second")
	life.set_clock(10.0 + CountryLife.FLEE_SECONDS * 0.3)
	var fled := life._animal_at(0)
	assert_true(
		fled.distance_to(troops[0]) > start.distance_to(troops[0]) + 60.0,
		(
			"away from the troops: %.0f -> %.0f"
			% [start.distance_to(troops[0]), fled.distance_to(troops[0])]
		)
	)
	assert_true(life._flight[0].x > 0.0, "east, away from troops to the west")
	life.set_clock(10.0 + CountryLife.FLEE_SECONDS + 0.1)
	assert_false(life.running(0), "calm again")
	assert_true(life._animal_at(0).distance_to(start) < 60.0, "back home grazing")
	life.free()


func test_farms_mills_and_willows_bring_the_hamlet_buildings() -> void:
	var seen := {}
	var dogs := 0
	for seed in 24:
		for kind: String in ["farmstead", "mill_yard", "willows"]:
			var plan := CountrysideLayout.Plan.new()
			plan.field = FIELD
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			CountrysideSets.lay(
				plan, rng, kind, Vector2(1800, -160), Vector4.ZERO, CountryScene.new()
			)
			for item in plan.items:
				if item.sheet in ["buildings", "village"] and item.cell >= 0:
					seen[EnvironmentKit.sheet(item.sheet).props[item.cell]] = true
			for herd in plan.herds:
				dogs += 1 if roundi(herd.z) == roundi(CountrysideSets.DOG) else 0
	for prop: String in [
		"farmhouse", "hay_barn", "granary", "smithy", "fisher_hut", "cottage_thatch", "great_barn"
	]:
		assert_true(seen.has(prop), "%s turns up (seen: %s)" % [prop, seen.keys()])
	assert_eq(dogs, 24, "a dog at every farm")


func test_birds_and_leaves_are_stamps_from_small_sheets() -> void:
	var birds := FieldLife.bird_sheet()
	assert_eq(birds.get_width(), FieldLife.SPRITE_CELL.x * FieldLife.SPRITE_COLUMNS)
	assert_eq(birds.get_height(), FieldLife.SPRITE_CELL.y * FieldLife.LOOKS.size(), "a row a look")
	var leaves := FieldDrift.leaf_sheet()
	assert_eq(
		Vector2i(leaves.get_width(), leaves.get_height()),
		Vector2i(FieldDrift.LEAF_TURNS, FieldDrift.LEAF_SQUASH) * FieldDrift.LEAF_CELL
	)
	var image := leaves.get_image()
	var middle := FieldDrift.LEAF_CELL / 2
	for step in FieldDrift.LEAF_SQUASH:
		for turn in FieldDrift.LEAF_TURNS:
			var cell := Vector2i(turn, step) * FieldDrift.LEAF_CELL
			assert_true(image.get_pixelv(cell + Vector2i(middle, middle)).a > 0.9, "a leaf drawn")
			assert_eq(image.get_pixelv(cell).a, 0.0, "clear corner")
	assert_true(FieldDrift.leaf_sheet() == leaves, "made once")
