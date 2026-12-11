extends TestCase
## The minimap snapshots simulation data, but camera and selection have their own cadence.


func test_minimap_follows_separate_world_selection_and_camera_changes() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 17, {&"pikeman": 1}, {&"archer": 1})
	var map := Minimap.new()
	tree.root.add_child(map)
	var view := Rect2(400, 200, 1200, 700)
	var squad := world.squads[0]
	var anchor := squad.anchor
	map.update_map(world, view, [])
	assert_eq(map._points[0], anchor)
	assert_eq(map._selected[0], 0)
	squad.anchor += Vector2(30, 0)
	map.update_map(world, view, PackedInt32Array([squad.id]))
	assert_eq(map._selected[0], 1, "selection need not wait for a simulation tick")
	assert_eq(map._points[0], anchor, "selection uses the copied squad positions")
	view.position += Vector2(20, 40)
	map.update_view(view)
	assert_eq(map._visible, view, "the camera can move without consulting the world")
	assert_eq(map._points[0], anchor, "camera rendering uses the last world snapshot")
	world.tick += 1
	map.update_map(world, view, PackedInt32Array([squad.id]))
	assert_eq(map._points[0], squad.anchor)
	var replacement := BattleSetup.open_field(db, 19, {&"pikeman": 2}, {&"archer": 1})
	replacement.tick = world.tick
	map.update_map(replacement, view, [])
	assert_eq(map._points.size(), 3, "a replacement world may have the same tick")
	assert_eq(map._selected[0], 0)
	map.free()


func test_idle_minimap_does_not_redraw_but_resizing_does() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 23, {&"pikeman": 1}, {&"archer": 1})
	var map := Minimap.new()
	var draws: Array[int] = [0]
	map.draw.connect(func() -> void: draws[0] += 1)
	tree.root.add_child(map)
	map.size = Vector2(220, 140)
	var view := Rect2(400, 200, 1200, 700)
	map.update_map(world, view, [])
	await frames(2)
	var start := draws[0]
	assert_true(start > 0, "the initial map draws")
	for i in 3:
		map.update_map(world, view, [])
		await frames(1)
	assert_eq(draws[0], start, "unchanged frames retain existing drawing commands")
	map.size += Vector2(12, 10)
	await frames(2)
	assert_true(draws[0] > start, "resizing invalidates the drawing commands")
	map.free()


func test_minimap_switches_between_authored_water_and_dry_fields() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var field := Rect2(0, 0, 800, 600)
	var river := SimWorld.new(db, 17, field)
	var water := FrontWater.new(field)
	water.add_band(360.0, 440.0, 300.0, 65.0)
	water.install(river)
	var plain := SimWorld.new(db, 17, field)
	var map := Minimap.new()
	map.update_map(river, field, [])
	assert_eq(map._water_areas, river.water.areas)
	assert_eq(map._water_areas.size(), 2)
	map.update_map(plain, field, [])
	assert_true(map._water_areas.is_empty())
	assert_eq(river.water.areas.size(), 2, "switching maps must not clear simulation terrain")
	map.free()
