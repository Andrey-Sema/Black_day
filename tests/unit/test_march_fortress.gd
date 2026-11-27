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
	assert_eq(MarchFortress.ram_age(ram, 101), -1)
	ram.shots = 1
	assert_eq(MarchFortress.ram_age(ram, 101), 0)
	assert_eq(MarchFortress.ram_shift(ram, 101), -17.0)
	assert_eq(MarchFortress.ram_age(ram, 108), 7)
	assert_true(MarchFortress.ram_shift(ram, ram.ready_at - 8) > 0)
	ram.state = SiegeMachine.State.DESTROYED
	assert_eq(MarchFortress.ram_age(ram, 108), -1)
	assert_eq(MarchFortress.ram_shift(ram, 108), 0.0)


func test_painted_towers_keep_a_contact_foot_and_a_distinct_cast_silhouette() -> void:
	var towers := TowerArt.STRUCTURES.get_image()
	var shadows := TowerArt.SHADOWS.get_image()
	assert_eq(towers.get_size(), Vector2i(TowerArt.CELL * Vector2(4, 2)))
	assert_eq(shadows.get_size(), Vector2i(TowerArt.SHADOW_CELL * Vector2(4, 2)))
	var silhouettes: Array[Rect2i] = []
	for value in TowerArt.Kind.size():
		var kind := value as TowerArt.Kind
		var art := towers.get_region(Rect2i(TowerArt.region(kind, TowerArt.CELL)))
		var shade := shadows.get_region(Rect2i(TowerArt.region(kind, TowerArt.SHADOW_CELL)))
		assert_true(art.get_used_rect().has_area(), str(kind))
		silhouettes.append(art.get_used_rect())
		var anchor := Vector2i(TowerArt.SHADOW_FOOT)
		assert_true(shade.get_pixelv(anchor).a > 0.45, str(kind))
		assert_true(shade.get_used_rect().end.x > anchor.x + 82, str(kind))
		assert_eq(shade.get_pixel(0, 0).a, 0.0)
	for i in silhouettes.size():
		assert_eq(silhouettes.count(silhouettes[i]), 1)


func test_tower_variant_follows_weapon_and_ruin_without_moving_the_site() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var bow := SiegeTower.new(2, db.siege.towers[&"arrow"])
	var cannon := SiegeTower.new(2, db.siege.towers[&"cannon"])
	assert_eq(TowerArt.variant(bow), TowerArt.Kind.ARROW)
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.GUN)
	var at := Vector2(1037, 98)
	cannon.upgrade(SiegeTower.Branch.POWER, db.siege)
	var scale := TowerArt.scale_for(cannon)
	var image := TowerArt.rect(at, TowerArt.CELL, TowerArt.FOOT, scale)
	var shade := TowerArt.rect(at, TowerArt.SHADOW_CELL, TowerArt.SHADOW_FOOT, scale)
	assert_eq(image.position + TowerArt.FOOT * scale, at)
	assert_eq(shade.position + TowerArt.SHADOW_FOOT * scale, at)
	cannon.hp = 1
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.GUN)
	cannon.hp = 0
	assert_eq(TowerArt.variant(cannon), TowerArt.Kind.RUIN)
