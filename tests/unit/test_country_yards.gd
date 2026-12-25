extends TestCase
## The yards of the countryside (CountrysideYards): fences close into one line, every house has
## a path from its door to the road, and the yard's things keep off the road and the houses.


func _plan(level: int, two_fronts: bool) -> CountrysideLayout.Plan:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field(two_fronts))
	return CountrysideLayout.compose(
		wall, "plain", CountryScene.named("raven_keep"), Vector4.ZERO, level
	)


func _name(item: CountrysideLayout.Item) -> String:
	return EnvironmentKit.sheet("yard").props[item.cell]


func test_a_fence_has_no_gaps_and_its_corners_meet() -> void:
	for kind: String in ["wattle", "paling", "drystone"]:
		var plan := CountrysideLayout.Plan.new()
		CountrysideYards.fence_round(plan, kind, Rect2(100, 100, 131, 63), "nwes")
		var across: Array[Vector2] = []
		var down: Array[Vector2] = []
		for item in plan.items:
			assert_eq(item.size, 1.0, "panels keep their baked length")
			if _name(item) == kind + "_x":
				across.append(item.foot)
			elif _name(item) == kind + "_y":
				down.append(item.foot)
		across.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y)
		assert_true(across.size() >= 8 and across.size() % 2 == 0, kind)
		var row := across.size() / 2
		for i in row - 1:
			assert_true(is_equal_approx(across[i + 1].x - across[i].x, CountrysideYards.PANEL.x))
		var west := across[0].x - CountrysideYards.PANEL.x * 0.5
		var east := across[row - 1].x + CountrysideYards.PANEL.x * 0.5
		for foot in down:
			assert_true(
				is_equal_approx(foot.x, west) or is_equal_approx(foot.x, east), "on a corner"
			)
		var south := down.map(func(foot: Vector2) -> float: return foot.y).max() as float
		assert_true(is_equal_approx(south, across[across.size() - 1].y), "the sides reach it")


func test_every_door_has_its_path() -> void:
	for two_fronts: bool in [false, true]:
		var plan := _plan(6, two_fronts)
		var steps: Array[Vector2] = []
		for patch in plan.ground:
			if patch.sheet == "yard" and _name(patch) == "path":
				steps.append(patch.foot)
		for home in plan.village.homes:
			var near := steps.any(func(at: Vector2) -> bool: return at.distance_to(home) < 16.0)
			assert_true(near, "a path from the door at %s" % home)


func test_yard_things_stand_off_the_road_and_the_houses() -> void:
	var plan := _plan(6, true)
	var things := 0
	for item in plan.items:
		if item.sheet != "yard" or _name(item).get_slice("_", 1) in ["x", "y", "post"]:
			continue
		things += 1
		assert_true(CountryGround.road_gap(plan, item.foot) > 9.0, "%s on a road" % _name(item))
		for house in plan.village.houses:
			var walls := CountrysideVillage.cover(house).grow(-4.0)
			assert_false(walls.has_point(item.foot), "%s in a house" % _name(item))
	assert_true(things > 20, "the yards are not empty: %d" % things)
