extends TestCase


func test_all_sixteen_baked_cells_have_an_unclipped_silhouette() -> void:
	var image := MarchFortress.ATLAS.get_image()
	var cell := Vector2i(MarchFortress.CELL * 2)
	assert_eq(image.get_size(), cell * 4)
	for i in 16:
		var origin := Vector2i(i % 4, i / 4) * cell
		var used := image.get_region(Rect2i(origin, cell)).get_used_rect()
		assert_true(used.has_area(), "empty module %d" % i)
		assert_true(
			Rect2i(Vector2i.ONE, cell - 2 * Vector2i.ONE).encloses(used), "bleeding module %d" % i
		)


func test_ram_has_one_contact_at_each_real_blow_and_none_on_arrival() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ram := SiegeMachine.new(1, db.siege.machines[&"ram"], 2, Vector2.ZERO)
	ram.state = SiegeMachine.State.WORK
	ram.ready_at = 101 + ram.profile.period
	assert_eq(SiegeEngineArt.work_age(ram, 101), -1)
	ram.shots = 1
	assert_eq(SiegeEngineArt.work_age(ram, 101), 0)
	assert_eq(MarchFortress.ram_shift(ram, 101), -17.0)
	assert_eq(SiegeEngineArt.work_age(ram, 108), 7)
	assert_true(MarchFortress.ram_shift(ram, 102) > MarchFortress.ram_shift(ram, 101))
	assert_true(MarchFortress.ram_shift(ram, 102) < MarchFortress.ram_shift(ram, 108))
	assert_true(MarchFortress.ram_shift(ram, ram.ready_at - 8) > 0)
	ram.state = SiegeMachine.State.DESTROYED
	assert_eq(SiegeEngineArt.work_age(ram, 108), -1)
	assert_eq(MarchFortress.ram_shift(ram, 108), 0.0)
