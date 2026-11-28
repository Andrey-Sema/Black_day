extends TestCase


func test_all_ammo_models_have_their_own_transparent_atlas_cells() -> void:
	var atlas := ProjectileArt.ATLAS.get_image()
	var shapes: Dictionary[int, bool] = {}
	assert_eq(ProjectileArt.SIZES.size(), SiegeShot.Payload.size())
	for entry: int in SiegeShot.Payload.values():
		var sprite := atlas.get_region(Rect2i(ProjectileArt.source(entry as SiegeShot.Payload)))
		assert_true(sprite.get_used_rect().has_area(), "ammunition %d has a sprite" % entry)
		assert_eq(sprite.get_pixel(0, 0).a, 0.0)
		shapes[hash(sprite.get_data())] = true
	assert_eq(shapes.size(), SiegeShot.Payload.size())


func test_all_troop_shot_types_use_the_same_model_on_both_teams() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ammo := SiegeShot.Payload
	var cases: Dictionary[StringName, SiegeShot.Payload] = {
		&"archer": ammo.ARROW,
		&"crossbowman": ammo.BOLT,
		&"musketeer": ammo.BULLET,
		&"slinger": ammo.SLING_STONE,
		&"grenadier": ammo.GRENADE,
		&"fire_mage": ammo.EMBER,
		&"dragon": ammo.EMBER,
		&"frost_mage": ammo.FROST,
		&"necromancer": ammo.ARCANE,
	}
	for def: UnitDef in db.units.values():
		if def.projectile == UnitDef.Projectile.NONE:
			continue
		var kinds: Array[SiegeShot.Payload] = []
		for team in 2:
			var shot := SimProjectile.new()
			shot.setup(1, SimUnit.new(1, def, team, Vector2.ZERO), Vector2(120, 4), 0, 12)
			kinds.append(SiegeShot.for_unit(shot.shooter_def))
		assert_eq(kinds[0], kinds[1], String(def.id))
		if cases.has(def.id):
			assert_eq(kinds[0], cases[def.id], String(def.id))
