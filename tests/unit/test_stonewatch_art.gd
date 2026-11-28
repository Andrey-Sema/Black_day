extends TestCase
## Material variants must preserve the original silhouettes and stay aligned with the siege.


func test_structures_keep_their_alignment_in_every_art_state() -> void:
	_check_family("bld_wall_segment", FortressArt.WALL)
	_check_family("bld_gate", FortressArt.GATE)
	_check_family("bld_tower", FortressArt.TOWER)
	var keep := CitadelBuildings.KEEP.get_image()
	assert_true(keep.get_used_rect().has_area())
	assert_eq(keep.get_pixel(0, 0).a, 0.0)


func test_ground_tracks_the_active_gate_and_hides_in_open_battle() -> void:
	var ground := StonewatchGround.new()
	ground._ready()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(0, -250, 1920, 1080)
	ground.render(camera, siege, 21.0, "ford")
	assert_true(ground.visible)
	var shader := ground.material as ShaderMaterial
	assert_eq(shader.get_shader_parameter("court_paving"), CitadelCourt.paving_masks())
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	var landmarks: Vector3 = shader.get_shader_parameter("landmarks")
	assert_true(
		landmarks.is_equal_approx(
			Vector3(siege.fortress.x, gate.center() * BattleSpace.DEPTH, siege.objective_x)
		)
	)
	var terrain: Vector4 = shader.get_shader_parameter("terrain_shape")
	assert_true(terrain.is_equal_approx(FrontArt.layout_for("ford", BattleSetup.FIELD)))
	ground.render(camera, siege, 23.0, "plain")
	assert_eq(shader.get_shader_parameter("terrain_shape"), Vector4.ZERO)
	ground.render(camera, null, 0.0, "")
	assert_true(not ground.visible)
	ground.free()


func _check_family(prefix: String, textures: Array[Texture2D]) -> void:
	for state in textures.size():
		var path := FortressArt.PATH + "%s_%d.png" % [prefix, state]
		var original := load(path) as Texture2D
		var actual := textures[state].get_image()
		var before := original.get_image()
		assert_eq(actual.get_size(), before.get_size(), path)
		assert_eq(actual.get_used_rect(), before.get_used_rect(), path)
		assert_eq(actual.get_pixel(0, 0).a, 0.0, path)


func test_farms_and_woodland_frame_the_playable_lanes() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for bounds: Rect2 in [BattleSetup.FIELD, db.siege.march_field()]:
		var wall := SiegeFortress.new(db.siege, bounds)
		var field := BattleSpace.PROJECTION * bounds
		var gate := wall.segments[wall.gate_index]
		var road := Rect2(wall.x, gate.center() * BattleSpace.DEPTH - 38, field.size.x - wall.x, 76)
		var pastures := 0
		var buildings := 0
		for patch in BattlefieldDressing.compose(wall, "plain"):
			if patch.kind >= BattlefieldDressing.Kind.OAKS:
				assert_true(not patch.rect.intersects(field))
				buildings += int(patch.kind >= BattlefieldDressing.Kind.FARM)
			else:
				assert_true(field.encloses(patch.rect))
				assert_true(not patch.rect.intersects(road), str(patch.kind))
				pastures += int(patch.kind == BattlefieldDressing.Kind.FIELD)
		assert_eq(pastures, 4)
		assert_true(buildings >= 3)


func test_terrain_variants_keep_reeds_out_of_crossings_and_rocks_off_roads() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bounds := db.siege.march_field()
	var wall := SiegeFortress.new(db.siege, bounds)
	var gate_y := wall.segments[wall.gate_index].center() * BattleSpace.DEPTH
	var ford := FrontArt.layout_for("ford", bounds)
	var port := FrontArt.layout_for("port", bounds)
	var pass_shape := FrontArt.layout_for("pass", bounds)
	var river_plants := 0
	var coast_plants := 0
	var shelf_rocks := 0
	for patch in BattlefieldDressing.compose(wall, "ford"):
		if patch.kind == BattlefieldDressing.Kind.REEDS:
			assert_true(
				patch.rect.end.y < gate_y - ford.w or patch.rect.position.y > gate_y + ford.w
			)
			river_plants += 1
	for patch in BattlefieldDressing.compose(wall, "port"):
		if patch.kind == BattlefieldDressing.Kind.REEDS:
			assert_true(absf(patch.rect.get_center().y - port.z) < 16.0)
			coast_plants += 1
	for patch in BattlefieldDressing.compose(wall, "pass"):
		if patch.kind == BattlefieldDressing.Kind.ROCKS:
			var on_shelf := patch.rect.position.x > pass_shape.y
			var away := (
				patch.rect.end.y < gate_y - pass_shape.w
				or patch.rect.position.y > gate_y + pass_shape.w
			)
			assert_true(on_shelf and away)
			shelf_rocks += 1
	assert_true(river_plants >= 8)
	assert_true(coast_plants >= 8)
	assert_true(shelf_rocks >= 8)
