extends TestCase
## A type of soldier first seen in the middle of a battle gets its atlas in the background
## (SoldierAtlases): no frame builds it whole, and it is the atlas render_texture() makes.


func after_each() -> void:
	SoldierAtlases.enabled = false


func _battle() -> SimWorld:
	var world := SimWorld.new(
		GameDB.load_default(SimWorld.TICK_RATE), 8, Rect2(-800, -800, 1600, 1600)
	)
	world.spawn_squad(&"swordsman", 0, Vector2(-200, -100), Vector2.RIGHT)
	return world


func _frame(art: SoldierArt, world: SimWorld) -> void:
	world.tick += 1
	art.render(world, 0.0, SoldierArt.VISIBLE_BOUNDS)


func test_a_new_type_waits_for_its_atlas_and_then_appears() -> void:
	SoldierAtlases.enabled = true
	var world := _battle()
	var art := SoldierArt.new()
	tree.root.add_child(art)
	_frame(art, world)
	var first: SoldierArt.Batch = art._batches[&"swordsman"]
	assert_true(first.node.texture != null, "the opening army is there at once")
	world.spawn_squad(&"pikeman", 1, Vector2(200, 100), Vector2.LEFT)
	world.spawn_squad(&"archer", 1, Vector2(200, -100), Vector2.LEFT)
	_frame(art, world)
	var late: SoldierArt.Batch = art._batches[&"pikeman"]
	assert_true(late.node.texture == null and not late.node.visible)
	assert_true(late.ids.size() > 0, "they are in the picture already, unseen")
	var frames := 0
	while art._atlases.busy() and frames < 5000:
		_frame(art, world)
		OS.delay_msec(1)
		frames += 1
	for kind: StringName in [&"pikeman", &"archer"]:
		var batch: SoldierArt.Batch = art._batches[kind]
		assert_true(batch.node.visible, kind)
		if batch.node.texture == null:
			fail("%s has no atlas" % kind)
			continue
		var whole := ArmySpriteCatalog.render_texture(kind).get_image()
		assert_true(batch.node.texture.get_image().get_data() == whole.get_data(), kind)
	art.free()


func test_a_new_battle_drops_the_atlases_on_their_way() -> void:
	SoldierAtlases.enabled = true
	var world := _battle()
	var art := SoldierArt.new()
	tree.root.add_child(art)
	_frame(art, world)
	world.spawn_squad(&"pikeman", 1, Vector2(200, 100), Vector2.LEFT)
	for i in 4:
		_frame(art, world)
	assert_true(art._atlases.busy())
	art.reset()
	assert_false(art._atlases.busy())
	_frame(art, world)
	var batch: SoldierArt.Batch = art._batches[&"pikeman"]
	assert_true(batch.node.texture != null and batch.node.visible)
	art.free()
