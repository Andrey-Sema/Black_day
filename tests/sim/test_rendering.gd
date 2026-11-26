extends TestCase
## Drawing work tied to the simulation tick: the landscape layer redraws only on a new tick,
## and soldiers regroup (cull, depth sort, frames) once per tick while every frame only
## moves them, writing one MultiMesh buffer per atlas.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_landscape_redraws_only_when_the_battle_changes() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(4, 1, 0))
	var layer := LandscapeLayer.new()
	tree.root.add_child(layer)
	var view := Rect2(0, 0, 1600, 900)
	for i in 5:
		layer.render(world, view.grow(i), Vector2i(0, 1))
		await frames(1)
	assert_eq(layer.redraws, 1, "same tick, a siege: one drawing despite camera moves")
	world.step()
	layer.render(world, view, Vector2i(0, 1))
	await frames(1)
	assert_eq(layer.redraws, 2, "a new tick redraws")
	layer.render(world, view, Vector2i(2, 1))
	await frames(1)
	assert_eq(layer.redraws, 3, "a new palette redraws")
	var field := BattleSetup.open_field(db, 2, {&"pikeman": 1}, {&"archer": 1})
	layer.render(field, view, Vector2i(2, 1))
	await frames(1)
	layer.render(field, view.grow(30.0), Vector2i(2, 1))
	await frames(1)
	assert_eq(layer.redraws, 5, "an open field's sky follows the camera")
	layer.queue_free()
	await frames(1)


func test_soldiers_regroup_once_per_tick_and_fill_the_multimesh_buffer() -> void:
	var world := BattleSetup.open_field(db, 7, {&"pikeman": 3, &"archer": 2}, {&"swordsman": 3})
	var art := SoldierArt.new()
	tree.root.add_child(art)
	var view := Rect2(-2000, -2000, 8000, 6000)
	art.render(world, 0.0, view, 0.016)
	var drawn := 0
	for batch: SoldierArt.Batch in art._batches.values():
		drawn += batch.count
		assert_eq(batch.frames.size(), batch.units.size())
		assert_true(batch.buffer.size() >= batch.count * SoldierArt.STRIDE)
		assert_eq(batch.node.multimesh.visible_instance_count, batch.count)
		if batch.count > 0:
			var first := batch.units[0]
			var foot: Vector2 = art.drawn[first.id]
			var origin_x := foot.x + batch.center.x * batch.buffer[0]
			assert_near(batch.buffer[3], origin_x, 0.01, "origin written for the first sprite")
			assert_eq(batch.buffer[5], 1.0, "unit scale on the y axis")
	assert_eq(drawn, world.units.size(), "every soldier is drawn once")
	var grouped := art._grouped_tick
	art.render(world, 0.5, view, 0.016)
	assert_eq(art._grouped_tick, grouped, "same tick: no regrouping")
	world.step()
	art.render(world, 0.0, view, 0.016)
	assert_eq(art._grouped_tick, world.tick, "a new tick regroups")
	art.render(world, 0.0, view.grow(1.0), 0.016)
	assert_eq(art._grouped_cull, SoldierArt._snapped(view.grow(105.0)))
	for batch: SoldierArt.Batch in art._batches.values():
		for i in range(1, batch.units.size()):
			assert_true(batch.units[i - 1].pos.y <= batch.units[i].pos.y, "depth order")
	art.reset()
	assert_true(art._def_batch.is_empty(), "a reset forgets the cached atlases")
	art.queue_free()
	await frames(1)
