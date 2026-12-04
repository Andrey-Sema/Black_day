extends TestCase
## The native kernels (native/, docs/CPP_MODULES.md) compute exactly what their GDScript
## references do (criteria P1 and P3). Without the library (a platform it is not built for, or
## run_tests --no-native) the reference runs alone and these checks have nothing to compare.


func test_the_separation_kernel_matches_the_reference_push_for_push() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(
		db, BattleSetup.commander_replay(4, AssaultDirector.Difficulty.VETERAN, 0)
	)
	assert_true(world.native != null, "the library is loaded")
	var query: Array[SimUnit] = []
	var reference: Array[Vector2] = []
	var native: Array[Vector2] = []
	var compared := 0
	while world.tick < SimWorld.TICK_RATE * 60 and world.get_winner() == SimWorld.NO_WINNER:
		world.step()
		if world.tick % 7 != 0:
			continue
		Movement.find_pushes(world, reference, query)
		world.native.separation_pushes(world, native)
		assert_eq(native.size(), reference.size())
		for i in reference.size():
			if native[i] != reference[i]:  # exact: bit for bit, not approximately
				fail("tick %d body %d: %s != %s" % [world.tick, i, native[i], reference[i]])
				return
			compared += int(reference[i] != Vector2.ZERO)
	assert_true(compared > 100, "pushes were compared: %d" % compared)


func test_a_battle_is_the_same_with_and_without_the_library() -> void:
	if not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.commander_replay(9, AssaultDirector.Difficulty.VETERAN, 0)
	if not NativeBridge.enabled:
		return  # run_tests --no-native
	var with_library := BattleSetup.from_replay(db, replay)
	NativeBridge.enabled = false
	var without := BattleSetup.from_replay(db, replay)
	NativeBridge.enabled = true
	assert_true(with_library.native != null and without.native == null)
	for tick in SimWorld.TICK_RATE * 45:
		with_library.step()
		without.step()
		if tick % 100 == 0 and with_library.checksum() != without.checksum():
			fail("the battles part at tick %d" % with_library.tick)
			return
	assert_eq(with_library.checksum(), without.checksum())


func test_the_bridge_falls_back_without_the_library() -> void:
	var was := NativeBridge.enabled
	NativeBridge.enabled = false
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	NativeBridge.enabled = was
	assert_true(world.native == null, "switched off: the GDScript reference")
	world.spawn_squad(&"militia", 0, Vector2(400, 300), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(460, 300), Vector2.LEFT)
	for i in 40:
		world.step()
	assert_empty(world.validate())


func test_civilians_slip_through_the_crowd_alike_in_both() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 6, BattleSetup.FIELD)
	assert_true(world.native != null)
	world.spawn_squad(&"refugees", 0, Vector2(500, 300), Vector2.LEFT)
	world.spawn_squad(&"militia", 0, Vector2(505, 305), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(530, 300), Vector2.LEFT)
	var query: Array[SimUnit] = []
	var reference: Array[Vector2] = []
	var native: Array[Vector2] = []
	for i in 12:
		world.step()
		Movement.find_pushes(world, reference, query)
		world.native.separation_pushes(world, native)
		assert_eq(native, reference)
	for unit in world.units:
		if unit.def.has_tag(&"civilian"):
			assert_eq(unit.shoved, Vector2.ZERO, "nobody shoves a refugee")


func test_the_grid_rejects_invalid_geometry_and_recovers_for_the_next_call() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var kernel: Object = ClassDB.instantiate(NativeBridge.CLASS)
	var positions := PackedVector2Array([Vector2.ZERO, Vector2(4, 0)])
	var radii := PackedFloat64Array([6.0, 6.0])
	var heights := PackedFloat64Array([0.0, 0.0])
	var ids := PackedInt64Array([1, 2])
	var flags := PackedByteArray([NativeBridge.ALIVE | NativeBridge.LOOKS, NativeBridge.ALIVE])
	var printing := Engine.print_error_messages
	Engine.print_error_messages = false
	var huge_grid: PackedVector2Array = kernel.call(
		"separation_pushes",
		PackedVector2Array(
			[Vector2(-549755813888.0, -549755813888.0), Vector2(549755813888.0, 549755813888.0)]
		),
		radii,
		heights,
		ids,
		flags,
		6.0,
		2.0,
		8
	)
	var bad_position: PackedVector2Array = kernel.call(
		"separation_pushes",
		PackedVector2Array([Vector2(NAN, 0), positions[1]]),
		radii,
		heights,
		ids,
		flags,
		6.0,
		2.0,
		8
	)
	var bad_radius: PackedVector2Array = kernel.call(
		"separation_pushes", positions, radii, heights, ids, flags, INF, 2.0, 8
	)
	Engine.print_error_messages = printing
	assert_true(huge_grid.is_empty())
	assert_true(bad_position.is_empty())
	assert_true(bad_radius.is_empty())
	var correct: PackedVector2Array = kernel.call(
		"separation_pushes", positions, radii, heights, ids, flags, 6.0, 2.0, 8
	)
	assert_eq(correct, PackedVector2Array([Vector2(-3, 0), Vector2.ZERO]))


func test_coincident_bodies_compare_full_width_ids_without_overflow() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var kernel: Object = ClassDB.instantiate(NativeBridge.CLASS)
	var looks := NativeBridge.ALIVE | NativeBridge.LOOKS
	var pushes: PackedVector2Array = kernel.call(
		"separation_pushes",
		PackedVector2Array([Vector2(-64, -64), Vector2(-64, -64)]),
		PackedFloat64Array([6.0, 6.0]),
		PackedFloat64Array([0.0, 0.0]),
		PackedInt64Array([9223372036854775807, -9223372036854775807 - 1]),
		PackedByteArray([looks, looks]),
		6.0,
		2.0,
		8
	)
	assert_eq(pushes, PackedVector2Array([Vector2(5, 0), Vector2(-5, 0)]))


func test_dense_melee_uses_the_same_lowest_ids_in_the_same_order() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 7, BattleSetup.FIELD)
	world.spawn_squad(&"militia", 0, Vector2(300, 300), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(400, 400), Vector2.LEFT)
	world.spawn_squad(&"militia", 1, Vector2(500, 500), Vector2.LEFT)
	for i in world.units.size():
		var unit := world.units[i]
		unit.pos = Vector2(510.0 + float(i % 5), 508.0 + float(i % 7))
		world.grid.move(unit)
	assert_true(world.units.size() > 2 * Movement.MAX_PUSHES_PER_UNIT + 2)
	var query: Array[SimUnit] = []
	var reference: Array[Vector2] = []
	var native: Array[Vector2] = []
	Movement.find_pushes(world, reference, query)
	world.native.separation_pushes(world, native)
	assert_true(reference.any(func(push: Vector2) -> bool: return push != Vector2.ZERO))
	assert_eq(native, reference)
