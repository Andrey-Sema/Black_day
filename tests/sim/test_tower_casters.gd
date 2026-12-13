extends TestCase
## Casts are presentation-only: no added troops, attacks, timers or saved state.

const CAMERA := Rect2(-200.0, -200.0, 5000.0, 5000.0)
const PROFILES: Array[StringName] = [&"arcane", &"frost", &"flame"]

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_original_tower_fires_once_and_its_projectile_keeps_the_impact() -> void:
	for look: StringName in PROFILES:
		var world := _world()
		var siege := world.siege
		var section := siege.fortress.segments[siege.fortress.gate_index + 1]
		siege.build_tower(section.index, look)
		world.spawn_squad(
			&"militia", 1, Vector2(siege.fortress.x + 180, section.center()), Vector2.LEFT
		)
		world.spawn_squad(&"militia", 0, Vector2(300, 300), Vector2.RIGHT)
		world.step()
		assert_eq(siege.shots.size(), 1, String(look))
		if siege.shots.is_empty():
			continue
		var shot := siege.shots[0]
		assert_eq(shot.look, look)
		var checksum := world.checksum()
		var soldiers := world.units.size()
		var snapshot := BattleSnapshot.new()
		snapshot.capture(world, CAMERA)
		assert_eq(snapshot.caster_decks.size(), 1)
		var deck := snapshot.caster_decks[0]
		assert_eq(deck.fired_at, shot.start_tick)
		for person in 2:
			assert_eq(TowerCasterArt.pose(deck, person, shot.start_tick).y, SliceRig.Pose.ATTACK)
		assert_true(not snapshot.muzzles[0].is_zero_approx())
		assert_true(
			SiegeFlightArt.flight(shot, shot.start_tick, snapshot.muzzles[0]).is_equal_approx(
				TowerCasterArt.hand(deck, shot)
			)
		)
		assert_eq(
			SiegeFlightArt.flight(shot, shot.hit_tick, snapshot.muzzles[0]),
			BattleSpace.project(shot.point)
		)
		assert_eq(world.units.size(), soldiers)
		assert_eq(world.checksum(), checksum)


func test_facing_uses_target_not_wall_and_old_flight_anchor_survives_destruction() -> void:
	var world := _world()
	var siege := world.siege
	var west := siege.works.build_tower(Vector2(300.0, 310.0), &"frost")
	var east := siege.works.build_tower(Vector2(700.0, 310.0), &"frost")
	assert_true(west != null and east != null)
	var left := _shot(world, west, -1)
	var right := _shot(world, east, 1)
	var snapshot := BattleSnapshot.new()
	snapshot.capture(world, CAMERA)
	assert_eq(snapshot.caster_decks.size(), 2)
	assert_eq(snapshot.caster_decks[0].side, -1.0)
	assert_eq(snapshot.caster_decks[1].side, 1.0)
	assert_true(
		(
			SiegeFlightArt.flight(left, left.start_tick, snapshot.muzzles[0]).x
			< TowerCasterArt.caster_foot(snapshot.caster_decks[0], 0, float(left.start_tick)).x
		)
	)
	assert_true(
		(
			SiegeFlightArt.flight(right, right.start_tick, snapshot.muzzles[1]).x
			> TowerCasterArt.caster_foot(snapshot.caster_decks[1], 1, float(right.start_tick)).x
		)
	)
	assert_true(not snapshot.muzzles[0].is_zero_approx())
	var offset := snapshot.muzzles[0]
	west.hp = 0
	snapshot.capture(world, CAMERA)
	assert_eq(snapshot.caster_decks.size(), 1)
	assert_eq(snapshot.muzzles[0], offset)


func test_short_shot_pause_and_loaded_world_do_not_create_a_spurious_cast() -> void:
	var world := _world()
	var tower := world.siege.works.build_tower(Vector2(300.0, 310.0), &"flame")
	assert_true(tower != null)
	var snapshot := BattleSnapshot.new()
	var shot := _shot(world, tower, 1)
	snapshot.capture(world, CAMERA)
	var deck := snapshot.caster_decks[0]
	var still := TowerCasterArt.caster_foot(deck, 0, 0.5)
	assert_eq(TowerCasterArt.caster_foot(deck, 0, 0.5), still, "paused render time")
	assert_false(
		TowerCasterArt.caster_foot(deck, 0, 1.5).is_equal_approx(still), "advancing render time"
	)
	world.siege.shots.clear()
	snapshot.capture(world, CAMERA)
	assert_eq(snapshot.caster_decks[0].fired_at, shot.start_tick)
	var loaded := _world()
	assert_true(loaded.siege.works.build_tower(Vector2(300.0, 310.0), &"flame") != null)
	assert_true(loaded.siege.works.build_tower(Vector2(500.0, 310.0), &"tar") != null)
	snapshot.capture(loaded, CAMERA)
	assert_eq(snapshot.caster_decks.size(), 1, "tar shares the old look, it does not get casters")
	deck = snapshot.caster_decks[0]
	assert_eq(deck.fired_at, -1)
	assert_eq(snapshot.muzzles.size(), 0)
	var idle := TowerCasterArt.caster_foot(deck, 0, 1.0)
	assert_false(TowerCasterArt.caster_foot(deck, 0, 5.0).is_equal_approx(idle))
	assert_true(deck.body.has_point(TowerCasterArt.caster_foot(deck, 1, 1.0)))


func test_accelerated_frame_can_show_a_cast_even_after_its_projectile_landed() -> void:
	var world := _world()
	var siege := world.siege
	var tower := siege.works.build_tower(Vector2(300.0, 310.0), &"arcane")
	assert_true(tower != null)
	world.tick = 42
	tower.ready_at = 37 + SiegeWarfare.reload_ticks(siege.tower_rate, tower.profile.period)
	var snapshot := BattleSnapshot.new()
	snapshot.capture(world, CAMERA)
	assert_eq(snapshot.caster_decks[0].fired_at, 37)
	assert_true(snapshot.shots.is_empty(), "did not add a visual or combat projectile")
	tower.sabotaged_until = tower.ready_at
	snapshot.capture(world, CAMERA)
	assert_eq(snapshot.caster_decks[0].fired_at, -1, "a disabled tower does not cast")


func _world() -> SimWorld:
	var world := SimWorld.new(db, 1813, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


static func _shot(world: SimWorld, tower: SiegeTower, side: int) -> SiegeShot:
	var origin := tower.point(world.siege.fortress)
	var shot := SiegeShot.new(
		SiegeShot.Target.AREA, 0, origin, origin + Vector2(side * 125, 0), world.tick, 7, 30
	)
	shot.look = tower.profile.id
	world.siege.shots.append(shot)
	return shot
