extends TestCase
## The keep's village outside the walls (CountrysideVillage, VillageLife, 0.20.0): it grows
## with the house level without moving the rest of the countryside, a raid leaves cottages
## burning, and the villagers go about their day and run indoors when the enemy comes.


func test_the_village_grows_with_the_houses_and_leaves_the_rest_in_place() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var scene := CountryScene.named("white_mill")
	var small := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 0)
	var large := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 6)
	var street := CountrysideVillage.HOUSES
	var hamlets := CountrysideVillage.HAMLET
	assert_eq(small.village.homes.size(), street[0] + hamlets[0] * 2)
	assert_eq(large.village.homes.size(), street[6] + hamlets[6] * 2)
	assert_true(large.village.chapel.is_finite(), "a large village has its chapel")
	assert_false(small.village.chapel.is_finite())
	assert_true(large.village.stall.is_finite() and large.village.well.is_finite())
	assert_eq(small.village.home_parts.size(), small.village.homes.size())
	# Outside the reserved ground nothing moves when the village grows.
	var outside := func(plan: CountrysideLayout.Plan) -> Array[Vector2]:
		var feet: Array[Vector2] = []
		for item in plan.items:
			if not plan.is_reserved(item.foot):
				feet.append(item.foot)
		feet.sort()
		return feet
	assert_eq(outside.call(small), outside.call(large))
	for plan: CountrysideLayout.Plan in [small, large]:
		assert_true(plan.parcels.size() <= CountrysideLayout.MAX_PARCELS)
		for home in plan.village.homes:
			var road := plan.village.road_at(home.x)
			assert_true(absf(home.y - road) > 30.0, "cottages stand off the road")
	var a := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 3)
	var b := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 3)
	assert_eq(a.village.homes, b.village.homes, "the same village every time")


func test_a_raid_leaves_two_cottages_burning() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var scene := CountryScene.named("default")
	var calm := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 2, false)
	var raided := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 2, true)
	var burning := func(plan: CountrysideLayout.Plan) -> int:
		return (
			plan
			. items
			. filter(func(item: CountrysideLayout.Item) -> bool: return item.life == "blaze")
			. size()
		)
	assert_eq(burning.call(calm), 0)
	assert_eq(burning.call(raided), 2)
	assert_true(raided.village.plundered)


func test_villagers_go_about_their_day_carry_the_tax_and_hide() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field())
	var plan := CountrysideLayout.compose(
		wall, "plain", CountryScene.named("default"), Vector4.ZERO, 4
	)
	var life := VillageLife.new()
	tree.root.add_child(life)
	life.take(plan.village)
	life.show_folk(14, true)
	for i in 600:
		life._process(0.1)
	var out := life.walkers.size()
	assert_true(out >= 6 and out <= VillageLife.MAX_OUT, "villagers out: %d" % out)
	var taxed := false
	var moved := 0
	var start: Array[Vector2] = []
	for walker in life.walkers:
		start.append(walker.pos)
	for i in 900:
		life._process(0.1)
		for walker in life.walkers:
			taxed = taxed or walker.doing == VillageLife.Chore.TAX
	for i in mini(start.size(), life.walkers.size()):
		assert_true(life.walkers[i].pos.is_finite())
		moved += int(life.walkers[i].pos.distance_to(start[i]) > 4.0)
	assert_true(moved >= 3, "villagers go about their errands: %d moved" % moved)
	assert_true(taxed, "someone carries the tax up to the keep")
	life.show_folk(14, false)
	for i in 400:
		life._process(0.1)
	assert_eq(life.walkers.size(), 0, "everyone indoors when the enemy comes")
	await frames(1)
	life.queue_free()
