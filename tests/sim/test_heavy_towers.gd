extends TestCase
## The 400-gold ballista (a bolt through the whole line) and the 480-gold catapult (a great
## stone into the crowd), and the looks their shots carry for the art.

const ACTION := SiegeCommand.Action

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_prices_and_profiles() -> void:
	var towers := db.siege.towers
	assert_eq(towers[&"ballista"].cost, 400)
	assert_eq(towers[&"catapult"].cost, 480)
	assert_eq(towers[&"ballista"].mode, &"skewer")
	assert_eq(towers[&"catapult"].mode, &"catapult")
	var economy := db.rules.economy
	assert_eq(CampaignFort.cost_of(economy, ACTION.BUILD_TOWER, towers[&"catapult"]), 480)


func test_a_ballista_bolt_runs_through_the_line() -> void:
	var world := _world(31)
	var siege := world.siege
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	var site := roundi(section.center())
	siege.build_tower(section.index, &"ballista", site)
	var column := world.spawn_squad(
		&"militia", 1, Vector2(siege.fortress.x + 260.0, site), Vector2.LEFT
	)
	world.spawn_squad(&"militia", 0, Vector2(300.0, 300.0), Vector2.RIGHT)
	var shot := _first_shot(world)
	assert_true(shot != null, "the ballista fired")
	assert_true(shot.skewer, "a bolt that flies on")
	assert_eq(shot.look, &"ballista")
	_check_painted_launch(siege, shot)
	assert_near(
		shot.skewer_from.distance_to(shot.point),
		siege.catalog.number("skewer_length"),
		1.0,
		"it carries on past the aim"
	)
	while not siege.shots.is_empty():
		world.step()
	var hurt := column.members.filter(func(unit: SimUnit) -> bool: return unit.hp < unit.def.max_hp)
	var fallen := column.def.squad_size - column.members.size()
	assert_true(hurt.size() + fallen >= 2, "more than one soldier hit")


func test_a_catapult_lobs_a_wide_stone_and_crushes_engines() -> void:
	var world := _world(32)
	var siege := world.siege
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	siege.build_tower(section.index, &"catapult")
	world.spawn_squad(
		&"militia", 1, Vector2(siege.fortress.x + 400.0, section.center()), Vector2.LEFT
	)
	world.spawn_squad(&"militia", 0, Vector2(300.0, 300.0), Vector2.RIGHT)
	var shot := _first_shot(world)
	assert_true(shot != null, "the catapult threw")
	assert_true(shot.lob, "a high throw")
	assert_eq(shot.radius, siege.catalog.towers[&"catapult"].splash)
	assert_eq(ProjectileArt.siege_look(shot.look), &"stone")
	assert_true(siege.catalog.number("catapult_engine_factor") > 1.0)
	_check_painted_launch(siege, shot)


func _check_painted_launch(siege: SiegeBattle, shot: SiegeShot) -> void:
	var tower := siege.towers[roundi(shot.origin.y)]
	var foot := MarchFortress.tower_foot(siege, tower.site)
	var launch: Vector2
	if shot.look == &"catapult":
		# World scale at this site: deck at 88 px, axle 18.25 px higher, lever 66 px.
		var size := TowerWeaponArt.LEVER.get_size() * (66.0 / TowerWeaponArt.LEVER.get_width())
		var cup := (size * (Vector2(0.9357, 0.2135) - Vector2(0.163, 0.4944))).rotated(-1.17)
		launch = foot + Vector2(0.5, -106.25) + cup
	else:
		var model := TowerArt.own_picture(shot.look)
		assert_true(model != null)
		var body := TowerArt.artillery_body(foot, shot.look, model)
		launch = TowerWeaponArt.launch(shot.look, body)
	var offset := SiegeFlightArt.muzzle_offset(siege, shot)
	assert_false(offset.is_zero_approx())
	assert_true(
		SiegeFlightArt.flight(shot, shot.start_tick, offset).is_equal_approx(launch),
		"the projectile starts at the visible weapon"
	)
	assert_eq(SiegeFlightArt.flight(shot, shot.hit_tick, offset), BattleSpace.project(shot.point))
	assert_eq(TowerWeaponArt.fire_age(tower, shot.start_tick), 0.0)
	assert_eq(TowerWeaponArt.fire_age(tower, tower.ready_at + 20.0), float(tower.profile.period))
	assert_true(ProjectileArt.sprite(ProjectileArt.siege_look(shot.look)) != null)


func test_a_ram_takes_less_of_the_extra_damage_of_towers() -> void:
	var world := _world(3)
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var siege := world.siege
	var ram := SiegeMachine.new(1, db.siege.machines[&"ram"], 0, Vector2.ZERO)
	var catapult := SiegeMachine.new(2, db.siege.machines[&"catapult"], 0, Vector2.ZERO)
	assert_eq(SiegeWarfare.engine_factor(siege, catapult, 2.6), 2.6)
	assert_near(SiegeWarfare.engine_factor(siege, ram, 2.6), 2.12)
	assert_eq(SiegeWarfare.engine_factor(siege, ram, 1.0), 1.0, "no bonus, nothing to lose")


func test_every_missile_has_a_look() -> void:
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.is_ranged():
			assert_true(ProjectileArt.LENGTH.has(ProjectileArt.unit_look(def)), String(id))
	for id: StringName in db.siege.towers:
		var mode := db.siege.towers[id].mode
		if mode in [&"watch", &"heal", &"repair"]:
			continue
		assert_false(ProjectileArt.siege_look(id).is_empty(), "%s has a shot look" % id)
	for id: StringName in db.siege.machines:
		if db.siege.machines[id].mode in [&"lob", &"bolt", &"ball"]:
			assert_false(ProjectileArt.siege_look(id).is_empty(), "%s has a shot look" % id)


func test_all_looks_have_art_with_priority_for_the_two_tower_sprites() -> void:
	for look in ProjectileArt.LENGTH:
		var texture := ProjectileArt.sprite(look)
		var tile := texture as AtlasTexture
		if look in [&"ballista_bolt", &"stone"]:
			assert_true(texture != null and tile == null, String(look))
			if texture != null:
				assert_eq(texture.resource_path, ProjectileArt.ROOT + String(look) + ".png")
		else:
			assert_true(tile != null, String(look))
			if tile == null:
				continue
			var index: int = ProjectileArt.ATLAS_TILES[look]
			var size := ProjectileArt.ATLAS_CELL
			var columns := ProjectileArt.ATLAS_COLUMNS
			var origin := Vector2i(index % columns, index / columns) * size
			assert_eq(tile.atlas, ProjectileArt.ATLAS)
			assert_true(tile.filter_clip and tile.region.has_area(), String(look))
			assert_true(Rect2(origin, size).encloses(tile.region), String(look))
			assert_true(tile.region.size.x < size.x, String(look))
	assert_eq(ProjectileArt.sprite(&"unknown"), null)


func _world(seed_value: int) -> SimWorld:
	var world := SimWorld.new(db, seed_value, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


static func _first_shot(world: SimWorld) -> SiegeShot:
	for i in SimWorld.TICK_RATE * 8:
		world.step()
		if not world.siege.shots.is_empty():
			return world.siege.shots[0]
	return null
