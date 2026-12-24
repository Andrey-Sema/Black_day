extends TestCase
## The towers in the walls wear the stone of their castle (WallTowerArt).


func _castle(id: int) -> SiegeBattle:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var siege := SiegeBattle.new(db.siege, db.siege.march_field(true, true))
	siege.fortress.reshape(db.siege, id)
	return siege


func test_every_castle_has_its_own_towers() -> void:
	for id in range(1, 8):
		var picture := WallTowerArt.sheet(_castle(id).fortress)
		assert_true(picture != null, "castle %d" % id)
		if picture != null:
			assert_eq(picture.get_size(), WallTowerArt.CELL * WallTowerArt.GRID * 2.0)
	assert_eq(WallTowerArt.WEAPONS.get_size(), WallTowerArt.WEAPON_CELL * Vector2(4, 1) * 3.0)


func test_the_art_covers_what_a_wall_may_take_and_nothing_else() -> void:
	var siege := _castle(1)
	for kind: StringName in siege.catalog.towers:
		assert_eq(kind in WallTowerArt.KINDS, siege.catalog.towers[kind].in_wall, str(kind))
	assert_true(WallTowerWorks.build(siege, 3, &"ballista"))
	var entry := siege.tower_on(3)
	assert_true(WallTowerArt.shows(siege, entry))
	var field := siege.works.build_tower(Vector2(900, 700), &"ballista")
	assert_true(field != null)
	if field != null:
		assert_false(WallTowerArt.shows(siege, field), "a tower on the ground keeps its own art")
	var gun := siege.works.build_tower(Vector2(900, 1000), &"cannon")
	assert_true(gun != null)
	if gun != null:
		assert_true(WallTowerArt.shows(siege, gun), "but a cannon stands on the castle's tower")
		assert_false(TowerArt.has_weapon(gun))


func test_shots_leave_the_gun_on_its_deck_on_either_side() -> void:
	var siege := _castle(1)
	var section := 2
	for kind: StringName in WallTowerArt.EXITS:
		assert_true(WallTowerWorks.build(siege, section, kind))
		var entry := siege.tower_on(section)
		section += 3
		if entry == null:
			fail("no tower")
			return
		var origin := entry.point(siege.fortress)
		var foot := MarchFortress.tower_foot(siege, entry.site)
		for side: float in [1.0, -1.0]:
			var target := origin + Vector2(200.0 * side, 0.0)
			var shot := SiegeShot.new(SiegeShot.Target.AREA, 0, origin, target, 12, 20, 1)
			shot.look = kind
			shot.weapon_side = side
			var offset := SiegeFlightArt.muzzle_offset(siege, shot)
			var mouth := SiegeFlightArt.flight(shot, shot.start_tick, offset)
			var expected := foot + WallTowerArt.EXITS[kind] * Vector2(side, 1.0)
			assert_true(mouth.is_equal_approx(expected), str(kind))
