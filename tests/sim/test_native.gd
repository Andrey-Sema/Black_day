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
