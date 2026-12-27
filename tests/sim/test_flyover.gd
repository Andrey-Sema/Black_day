extends TestCase
## Flight changes only the body's separation layer, not its targeting/render elevation.


func test_allied_flyer_crosses_stationary_formation_without_pushes() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 17, BattleSetup.FIELD)
	var flyer := _body(world, &"wyvern", Vector2(300, 360))
	var column: Array[SimUnit] = []
	for x: float in [350.0, 380.0, 410.0]:
		var foot := _body(world, &"militia", Vector2(x, 360))
		foot.still_ticks = Movement.SETTLED_TICKS
		column.append(foot)
	var pushes: Array[Vector2] = []
	var query: Array[SimUnit] = []
	for i in 135:
		world.tick = i
		Movement.move_towards(world, flyer, Vector2(490, 360), 0.1, 1.0)
		Movement.separate_bodies(world, pushes, query)
		assert_eq(flyer.shoved, Vector2.ZERO, "ground troops cannot push a flyer sideways")
	assert_true(flyer.pos.x > column[-1].pos.x + column[-1].def.radius)
	assert_eq(flyer.pos.y, 360.0)
	assert_eq(flyer.z, 0.0, "flight layer is not combat elevation")
	for i in column.size():
		assert_eq(column[i].pos, Vector2(350.0 + 30.0 * i, 360.0))
		assert_eq(column[i].shoved, Vector2.ZERO, "the flyer cannot displace ground troops")


func test_same_layer_bodies_still_push_with_exact_native_parity() -> void:
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 19, BattleSetup.FIELD)
	_body(world, &"militia", Vector2(300, 360))
	_body(world, &"militia", Vector2(300, 360))
	_body(world, &"wyvern", Vector2(500, 360))
	_body(world, &"wyvern", Vector2(500, 360))
	_body(world, &"wyvern", Vector2(700, 360))
	_body(world, &"militia", Vector2(700, 360))
	var reference: Array[Vector2] = []
	var native: Array[Vector2] = []
	var query: Array[SimUnit] = []
	for i in 2:
		world.tick = i
		Movement.find_pushes(world, reference, query)
		for row in world.units.size():
			var looks := (world.units[row].id + world.tick) % 2 == 0
			assert_eq(reference[row] != Vector2.ZERO, looks and row < 4, "separation row %d" % row)
		if world.native != null:
			assert_true(world.native.separation_pushes(world, native))
			assert_eq(native, reference, "air and ground push vectors must match exactly")


func _body(world: SimWorld, kind: StringName, point: Vector2) -> SimUnit:
	return world.spawn_squad(kind, 0, point, Vector2.RIGHT, 1).members[0]
