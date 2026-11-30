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
