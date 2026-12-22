extends TestCase
## The townsfolk on the courtyard (TownsfolkLayer, 0.17.0): as many as the houses hold come
## out, walk the paving on errands, the quarry's crew works its yard, and everyone goes home
## when the assault begins. Decoration only: the battle never changes.


func test_townsfolk_come_out_walk_about_and_hide_when_the_assault_begins() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	state.earn("assault", 3000)
	for kind: String in ["house", "market", "quarry", "cathedral"]:
		assert_eq(state.build(db, kind), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var before := world.checksum()
	var layer := TownsfolkLayer.new()
	tree.root.add_child(layer)
	layer.show_town(world, 10, 3, true)
	await frames(2)
	assert_eq(layer.walkers.size(), 13, "ten townsfolk and a crew of three")
	assert_eq(
		layer.walkers.filter(func(w: TownsfolkLayer.Walker) -> bool: return w.worker).size(), 3
	)
	var start: Array[Vector2] = []
	for walker in layer.walkers:
		start.append(walker.pos)
	for i in 120:
		layer._process(0.1)
	var moved := 0
	for i in layer.walkers.size():
		var walker := layer.walkers[i]
		assert_true(walker.pos.is_finite())
		moved += int(walker.pos.distance_to(start[i]) > 4.0)
	assert_true(moved >= 6, "people go about their errands: %d moved" % moved)
	layer.show_town(world, 4, 0, true)
	for i in 5:
		layer._process(0.1)
	var out := layer.walkers.filter(
		func(w: TownsfolkLayer.Walker) -> bool: return w.errand != TownsfolkLayer.Errand.HIDE
	)
	assert_eq(out.size(), 4, "the rest go home")
	layer.show_town(world, 10, 3, false)
	for i in 400:
		layer._process(0.1)
	assert_eq(layer.walkers.size(), 0, "everyone hides once the assault begins")
	await frames(1)
	assert_eq(world.checksum(), before, "the townsfolk never touch the battle")
	layer.queue_free()


func test_no_houses_no_townsfolk() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 41, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var layer := TownsfolkLayer.new()
	layer.show_town(world, 10, 0, true)
	layer._process(0.1)
	assert_eq(layer.walkers.size(), 0)
	layer.free()


## The world of the story's first castle with a house in the courtyard, one outside the rear
## wall and a market.
func _walled_town(outside_home: bool) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.earn("assault", 3000)
	assert_eq(state.build(db, "market"), "")
	var fort := CampaignBuildings.ready_fort(state, db)
	var ring := CampaignFort.saved_battle(db, fort).fortress.ring
	var outside := Vector2(ring.rear_x - 230.0, (ring.north_y + ring.south_y) * 0.5 + 220.0)
	assert_eq(state.build(db, "house", outside if outside_home else Vector2.INF), "")
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_the_walls_have_doors_north_and_south_in_line() -> void:
	var world := _walled_town(false)
	var wall := world.siege.fortress
	var doors := WallDoors.points(wall)
	assert_eq(doors.size(), 2, "a door in the north wall and one in the south")
	assert_eq(doors[0], CampaignDeployment.north_postern(wall), "the north one is the postern")
	assert_near(doors[0].x, doors[1].x, 0.01)
	var south := wall.ring.side_section_at(doors[1].x, false)
	assert_eq(doors[1].y, wall.ring.wall_line(south), "on the line of its module")
	for door in doors:
		var ends := WallDoors.passage(wall, door)
		assert_true(wall.ring.yard.has_point(ends[0]), "the inner end is in the courtyard")
		assert_true(wall.ring.outside(ends[1]), "the outer end is beyond the wall")


func test_townsfolk_cross_the_walls_only_through_doors_and_gates() -> void:
	var world := _walled_town(true)
	var layer := TownsfolkLayer.new()
	layer.show_town(world, 6, 0, true)
	var home := Vector2.INF
	for candidate in layer._homes:
		if not layer.inside(candidate):
			home = candidate
	assert_true(home.is_finite(), "a home outside the walls")
	var market: Vector2 = layer._doors["market"]
	assert_true(layer.inside(market))
	for trip: Array in [[home, market], [market, home]]:
		var path := layer._route(trip[0] as Vector2, trip[1] as Vector2)
		var crossings := 0
		var at: Vector2 = trip[0]
		for point in path:
			if layer.inside(point) != layer.inside(at):
				crossings += 1
				assert_true(_is_passage(layer, at, point), "crossed at a door or gate")
			at = point
		assert_eq(crossings, 1, "in or out once")
	layer.free()


func test_some_townsfolk_go_out_of_the_walls_and_come_back() -> void:
	var world := _walled_town(false)
	var before := world.checksum()
	var layer := TownsfolkLayer.new()
	layer.show_town(world, 12, 0, true)
	var went_out := 0
	var came_back := 0
	var was_out: Dictionary[TownsfolkLayer.Walker, bool] = {}
	var hidden_in_wall := 0
	for i in 3000:
		layer._process(0.1)
		for walker in layer.walkers:
			var out := not layer.inside(walker.pos)
			if out and not was_out.get(walker, false):
				went_out += 1
			elif not out and was_out.get(walker, false):
				came_back += 1
			was_out[walker] = out
			if out and layer.hidden(walker.pos) and not walker.path.is_empty():
				hidden_in_wall += 1
	assert_true(went_out >= 3, "people go out to the village: %d" % went_out)
	assert_true(came_back >= 2, "and come back: %d" % came_back)
	assert_true(hidden_in_wall > 0, "nobody is drawn over the masonry of a passage")
	assert_eq(world.checksum(), before)
	layer.free()


static func _is_passage(layer: TownsfolkLayer, a: Vector2, b: Vector2) -> bool:
	for ends in layer._passages:
		if (a == ends[0] and b == ends[1]) or (a == ends[1] and b == ends[0]):
			return true
	return false
