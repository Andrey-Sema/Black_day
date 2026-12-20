extends TestCase


func test_field_finishes_do_not_follow_the_camera_into_another_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, BattleSetup.FIELD)
	var camera := Rect2(0, -250, 1920, 1080)
	var ground := StonewatchGround.new()
	ground._ready()
	var shader := ground.material as ShaderMaterial
	ground.render(camera, siege, 0.0, "plain", "white_mill")
	assert_eq(shader.get_shader_parameter("field_finish"), int(CountryScene.FieldFinish.MILL_RILLS))
	assert_eq(shader.get_shader_parameter("burn_sites"), Vector4.ZERO)
	ground.render(camera, siege, 0.0, "plain", "cinder_yard")
	assert_eq(
		shader.get_shader_parameter("field_finish"), int(CountryScene.FieldFinish.BURNT_GROUND)
	)
	var burns: Vector4 = shader.get_shader_parameter("burn_sites")
	var field := BattleSpace.PROJECTION * siege.fortress.bounds
	assert_true(burns.y < field.position.y, "the northern anchor is outside the field")
	assert_true(burns.w > field.end.y, "the southern anchor is outside the field")
	for scene: String in ["raven_keep", "pale_bridge", "ash_citadel", ""]:
		ground.render(camera, siege, 0.0, "plain", scene)
		assert_eq(
			shader.get_shader_parameter("field_finish"),
			int(CountryScene.FieldFinish.ORIGINAL),
			scene
		)
		assert_eq(shader.get_shader_parameter("burn_sites"), Vector4.ZERO, scene)
	ground.free()
