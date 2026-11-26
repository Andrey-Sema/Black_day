extends TestCase
## Material variants must preserve the original silhouettes and stay aligned with the siege.


func test_structures_keep_their_alignment_in_every_art_state() -> void:
	_check_family("bld_wall_segment", FortressArt.WALL)
	_check_family("bld_gate", FortressArt.GATE)
	_check_family("bld_tower", FortressArt.TOWER)
	var keep := StonewatchStructures.KEEP.get_image()
	assert_true(keep.get_used_rect().has_area())
	assert_eq(keep.get_pixel(0, 0).a, 0.0)


func test_ground_tracks_the_active_gate_and_hides_in_open_battle() -> void:
	var ground := StonewatchGround.new()
	ground._ready()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(0, -250, 1920, 1080)
	ground.render(camera, BattleSetup.FIELD, siege)
	assert_true(ground.visible)
	var shader := ground.material as ShaderMaterial
	var gate := siege.fortress.segments[siege.fortress.gate_index]
	assert_eq(
		shader.get_shader_parameter("landmarks"),
		Vector3(siege.fortress.x, gate.center() * BattleSpace.DEPTH, siege.objective_x)
	)
	ground.render(camera, BattleSetup.FIELD, null)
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
