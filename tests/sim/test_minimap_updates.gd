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


## Draws of the map, its camera frame and its squad marks since the counters were made.
func _count_draws(map: Minimap) -> Array[int]:
	var draws: Array[int] = [0, 0, 0]
	map.draw.connect(func() -> void: draws[0] += 1)
	map._frame.draw.connect(func() -> void: draws[1] += 1)
	map._marks.draw.connect(func() -> void: draws[2] += 1)
	return draws


func test_the_camera_redraws_only_its_frame_and_a_tick_only_what_moved() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 29, {&"pikeman": 1}, {&"archer": 1})
	var map := Minimap.new()
	var draws := _count_draws(map)
	tree.root.add_child(map)
	map.size = Vector2(220, 140)
	var view := Rect2(400, 200, 1200, 700)
	map.update_map(world, view, [])
	await frames(2)
	assert_true(draws[0] > 0 and draws[1] > 0 and draws[2] > 0, "everything draws at first")
	var start: Array[int] = draws.duplicate()
	for i in 4:
		view.position += Vector2(15, 5)
		map.update_map(world, view, [])
		await frames(1)
	assert_eq(draws[1], start[1] + 4, "the frame follows the camera on every frame")
	assert_eq(draws[0], start[0], "panning does not redraw the map")
	assert_eq(draws[2], start[2], "panning does not redraw the squads")
	start = draws.duplicate()
	world.squads[0].anchor += Vector2(30, 0)
	world.tick += 1
	map.update_map(world, view, [])
	await frames(1)
	assert_eq(draws[2], start[2] + 1, "a tick moves the squads")
	assert_eq(draws[0], start[0], "the field and its works did not change")
	assert_eq(draws[1], start[1], "nor did the camera")
	start = draws.duplicate()
	map.update_map(world, view, PackedInt32Array([world.squads[0].id]))
	await frames(1)
	assert_eq(draws[2], start[2] + 1, "a new selection redraws the squads")
	assert_eq(draws[0] + draws[1], start[0] + start[1])
	start = draws.duplicate()
	var other := BattleSetup.open_field(db, 31, {&"pikeman": 1}, {&"archer": 1})
	other.bounds = Rect2(other.bounds.position, other.bounds.size * 1.25)
	map.update_map(other, view, [])
	await frames(1)
	assert_eq(draws, [start[0] + 1, start[1] + 1, start[2] + 1], "a new field redraws it all")
	start = draws.duplicate()
	map.size += Vector2(12, 10)
	await frames(2)
	assert_true(draws[0] > start[0] and draws[1] > start[1] and draws[2] > start[2], "resizing")
	map.free()


## The castle's ring is worked out once a world (Minimap._ring_ends): its lines are those the
## walls give on every tick, and a breach takes its section off the map.
func test_the_castle_ring_lines_follow_the_walls() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 23, AssaultDirector.Difficulty.RECRUIT, 0)
	state.fort["west_field"] = true
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	assert_true(wall.west_field and wall.ring != null, "a castle with a ring")
	var map := Minimap.new()
	tree.root.add_child(map)
	var view := Rect2(400, 200, 1200, 700)
	map.update_map(world, view, [])
	assert_eq(map._wall_lines, _walls(world), "the ring as the walls give it")
	var piece: SiegeSegment
	for section in wall.ring.pieces:
		if not section.passable():
			piece = section
	var standing := map._wall_lines.size()
	piece.hp = 0
	world.tick += 1
	map.update_map(world, view, [])
	assert_eq(map._wall_lines, _walls(world), "a breach leaves the map")
	assert_eq(map._wall_lines.size(), standing - 2)
	var other := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	map.update_map(other, view, [])
	assert_eq(map._wall_lines, _walls(other), "a new world, its own ring")
	assert_false(map._ring_ends.has(piece), "and nothing of the old one")
	map.free()


func _walls(world: SimWorld) -> Array[Vector2]:
	var wall := world.siege.fortress
	var lines: Array[Vector2] = []
	for section in wall.segments:
		if not section.passable():
			lines.append_array([Vector2(wall.x, section.band.x), Vector2(wall.x, section.band.y)])
	for section in wall.ring.pieces:
		if not section.passable():
			lines.append(wall.position_on(section, section.band.x))
			lines.append(wall.position_on(section, section.band.y))
	return lines
