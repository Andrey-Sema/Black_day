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
	assert_eq(small.village.homes.size(), _homes(0))
	assert_eq(large.village.homes.size(), _homes(6))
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


## Doors at [param level]: every street house, and the hamlets' houses that are not stores.
func _homes(level: int) -> int:
	var doors := CountrysideVillage.HOUSES[level]
	for roles: Array in CountrysideVillage.HAMLETS:
		for i in CountrysideVillage.HAMLET[level]:
			doors += int(str(roles[i]) not in CountrysideVillage.STORES)
	return doors


func test_every_trade_has_its_painted_house_and_workplace() -> void:
	var kit := EnvironmentKit.sheet("village")
	assert_true(kit != null and not kit.rects.is_empty(), "the village sheet is packed")
	assert_eq(kit.rects.size(), kit.props.size())
	assert_eq(kit.feet.size(), kit.props.size())
	var trades: Array[String] = []
	trades.append_array(CountrysideVillage.STREET)
	for roles: Array in CountrysideVillage.HAMLETS:
		for role: Variant in roles:
			trades.append(str(role))
	trades.append("post_mill")
	for trade in trades:
		var cells := EnvironmentKit.cells("village", trade)
		assert_eq(cells.size(), 1, trade)
		var box := EnvironmentKit.bounds_of(kit, cells[0])
		assert_true(box.size.x > 30.0 and box.end.y > -4.0, "%s stands on its foot" % trade)
		if CountrysideVillage.DOORS.has(trade):
			var door := CountrysideVillage.DOORS[trade]
			assert_true(door > box.position.x and door < box.end.x, "%s's door" % trade)
	for trade: String in ["cottage_thatch", "smithy", "bakery", "tavern"]:
		assert_true(
			(
				EnvironmentKit
				. anchor(kit, EnvironmentKit.cells("village", trade)[0], "smoke")
				. is_finite()
			)
		)
	assert_true(
		EnvironmentKit.anchor(kit, EnvironmentKit.cells("village", "smithy")[0], "glow").is_finite()
	)
	assert_true(
		(
			EnvironmentKit
			. anchor(kit, EnvironmentKit.cells("village", "post_mill")[0], "axle")
			. is_finite()
		)
	)


func test_the_artist_can_preview_two_burning_cottages() -> void:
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
	var worked := false
	var moved := 0
	var start: Array[Vector2] = []
	for walker in life.walkers:
		start.append(walker.pos)
	for i in 900:
		life._process(0.1)
		for walker in life.walkers:
			taxed = taxed or walker.doing == VillageLife.Chore.TAX
			worked = worked or (walker.doing == VillageLife.Chore.WORK and walker.path.is_empty())
	for i in mini(start.size(), life.walkers.size()):
		assert_true(life.walkers[i].pos.is_finite())
		moved += int(life.walkers[i].pos.distance_to(start[i]) > 4.0)
	assert_true(moved >= 3, "villagers go about their errands: %d moved" % moved)
	assert_true(taxed, "someone carries the tax up to the keep")
	assert_true(worked, "someone works at the anvil, the oven or the vats")
	life.show_folk(14, false)
	for i in 400:
		life._process(0.1)
	assert_eq(life.walkers.size(), 0, "everyone indoors when the enemy comes")
	await frames(1)
	life.queue_free()


func test_a_two_front_field_puts_the_village_in_quarters_under_the_long_walls() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var wall := SiegeFortress.new(db.siege, db.siege.march_field(true))
	assert_true(wall.west_field)
	var scene := CountryScene.named("white_mill")
	var field := BattleSpace.PROJECTION * wall.bounds
	var small := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 0)
	var large := CountrysideLayout.compose(wall, "plain", scene, Vector4.ZERO, 6)
	assert_true(large.village.homes.size() > small.village.homes.size(), "it grows")
	var grown := large.village.homes.size()
	assert_true(grown > _homes(6), "larger than the road village: %d homes" % grown)
	assert_true(large.village.chapel.is_finite() and large.village.well.is_finite())
	var rear := wall.ring.rear_x
	var parts: Array[int] = [0, 0, 0]
	for i in large.village.homes.size():
		var home := large.village.homes[i]
		parts[large.village.home_parts[i]] += 1
		# Off both columns' road, off the field, and within reach of the castle's corners.
		assert_false(field.has_point(home), "home %s stands off the battlefield" % home)
		assert_true(home.x > rear - 600.0 and home.x < wall.x + 600.0, "by the walls: %s" % home)
	assert_true(parts[0] > 0 and parts[2] > 0, "a north and a south quarter: %s" % [parts])
	# The tax goes in at the west gate, not over the north wall.
	var to_keep := large.village.to_keep
	assert_true(to_keep[0].x < rear and to_keep[to_keep.size() - 1].x > rear)
	var life := VillageLife.new()
	tree.root.add_child(life)
	life.take(large.village)
	life.show_folk(14, true)
	for i in 600:
		life._process(0.1)
	var home := large.village.homes[0]
	assert_true(life.poke(home + Vector2(0.0, 30.0)), "a click in the village brings folk out")
	life.show_folk(14, false)
	assert_false(life.poke(home), "nobody comes out while the enemy is about")
	await frames(1)
	life.queue_free()


func test_the_campaign_uses_the_intact_village_after_a_raid() -> void:
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	var sandbox := scene.instantiate()
	var hud := sandbox.get("_hud") as BattleHud
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await frames(2)
	sandbox.set_process(false)
	sandbox.set("scenario", 0)
	var campaign := sandbox.get("_campaign") as CampaignFlow
	campaign.state.phase = CampaignState.Phase.NIGHT
	campaign.state.raided = true
	sandbox.call("_show_village")
	var ground := sandbox.get("_ground") as StonewatchGround
	var village: Vector2i = ground.get("_village")
	assert_eq(village.y, 0, "a real campaign night never selects the burning art")
	sandbox.free()
