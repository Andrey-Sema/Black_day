extends TestCase

const ACTION := SiegeCommand.Action
const AT := Vector2(1594, 320)

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)
	_db.rules.misfortune.jam_chance = 0.0


func test_open_field_cannon_tracks_the_nearest_enemy_and_keeps_the_old_shot_direction() -> void:
	var world := _world()
	var cannon := _tower(world, &"cannon")
	var powder := _db.rules.economy.powder_per_cannon
	world.supplies = BattleSupplies.new({"powder": powder}, _db.rules.economy)
	world.spawn_squad(&"militia", 1, AT + Vector2(205, 0), Vector2.LEFT, 1)
	world.spawn_squad(&"militia", 1, AT - Vector2(120, 0), Vector2.RIGHT, 1)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 1)
	if world.siege.shots.is_empty():
		return
	var shot := world.siege.shots.front() as SiegeShot
	assert_true(shot.point.x < AT.x)
	assert_eq(cannon.weapon_side(), -1.0)
	assert_eq(TowerArt.bearing(world.siege.fortress, cannon), -1.0)
	assert_eq(world.supplies.powder, 0)
	assert_eq(SiegeFlightArt.launch_bearing(world.siege, shot), -1.0)
	var first_muzzle := SiegeFlightArt.muzzle_offset(world.siege, shot)

	world.spawn_squad(&"militia", 1, AT + Vector2(85, 0), Vector2.LEFT, 1)
	world.tick = 8 - posmod(cannon.site, 8)
	SiegeWarfare.update(world, world.siege)
	assert_eq(cannon.weapon_side(), 1.0, "tracking also works before the next shot")
	assert_eq(SiegeFlightArt.launch_bearing(world.siege, shot), -1.0, "an old muzzle does not move")
	assert_false(first_muzzle.is_zero_approx())
	assert_eq(SiegeFlightArt.muzzle_offset(world.siege, shot), first_muzzle)
	assert_eq(world.supplies.powder, 0, "turning does not consume powder")
	assert_true(world.tick < cannon.ready_at)


func test_automatic_guns_still_prioritize_an_engine_over_a_closer_straggler() -> void:
	var world := _world()
	var cannon := _tower(world, &"cannon")
	world.spawn_squad(&"militia", 1, AT - Vector2(75, 0), Vector2.RIGHT, 1)
	var engine := SiegeMachine.new(1, _db.siege.machines[&"catapult"], 3, AT + Vector2(225, 0))
	engine.state = SiegeMachine.State.WORK
	engine.ready_at = 999
	world.siege.machines.append(engine)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 1)
	if not world.siege.shots.is_empty():
		assert_eq(world.siege.shots[0].kind, SiegeShot.Target.MACHINE)
		assert_eq(world.siege.shots[0].target_id, engine.id)
	assert_eq(cannon.weapon_side(), 1.0)


func test_an_empty_cannon_still_tracks_without_firing() -> void:
	var world := _world()
	var cannon := _tower(world, &"cannon")
	world.supplies = BattleSupplies.new({"powder": 0}, _db.rules.economy)
	world.spawn_squad(&"militia", 1, AT - Vector2(94, 0), Vector2.RIGHT, 1)
	world.tick = 8 - posmod(cannon.site, 8)
	SiegeWarfare.update(world, world.siege)
	assert_eq(cannon.weapon_side(), -1.0)
	assert_empty(world.siege.shots)
	assert_eq(world.supplies.powder, 0)


func test_catapult_keeps_manual_aim_and_its_silhouette_turns_at_180_degrees() -> void:
	var world := _world()
	var catapult := _tower(world, &"catapult")
	world.spawn_squad(&"militia", 1, AT - Vector2(200, 0), Vector2.RIGHT, 1)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 0, "catapult never turns itself toward a target")
	assert_eq(TowerArt.bearing(world.siege.fortress, catapult), 1.0)
	var command := SiegeCommand.create(1, ACTION.AIM_TOWER, -1, [], SiegeCommand.AIM_RIGHT)
	command.point = AT
	assert_eq(command.validate(world), "")
	for i in 180 / roundi(_db.siege.number("tower_aim_step")):
		command.apply(world)
	assert_eq(absi(catapult.aim), 180)
	assert_eq(TowerArt.bearing(world.siege.fortress, catapult), -1.0)
	world.tick = catapult.ready_at
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 1)
	if not world.siege.shots.is_empty():
		assert_eq(SiegeFlightArt.launch_bearing(world.siege, world.siege.shots[0]), -1.0)


func test_old_replays_do_not_enable_automatic_gun_aiming() -> void:
	var replay := BattleSetup.commander_replay(52, 0, 0)
	assert_true(BattleSetup.from_replay(_db, Replay.from_json(replay.to_json())).siege.auto_guns)
	replay.setup.erase(SiegeBattle.AUTO_GUNS)
	assert_false(BattleSetup.from_replay(_db, Replay.from_json(replay.to_json())).siege.auto_guns)
	var world := _world()
	world.siege.auto_guns = false
	var cannon := _tower(world, &"cannon")
	world.spawn_squad(&"militia", 1, AT - Vector2(170, 0), Vector2.RIGHT, 1)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 0, "the old cone still faces east")
	assert_eq(cannon.aim, 0)


func test_a_wall_gun_tracks_along_its_own_front_not_into_the_courtyard() -> void:
	var world := _world()
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index + 1]
	world.siege.build_tower(section.index, &"cannon")
	var tower := world.siege.tower_on(section.index)
	assert_true(tower != null)
	if tower == null:
		return
	var origin := tower.point(wall)
	world.spawn_squad(&"militia", 1, origin - Vector2(95, 0), Vector2.RIGHT, 1)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 0, "a wall gun still has no inner firing slit")
	world.spawn_squad(&"militia", 1, origin + Vector2(35, 125), Vector2.LEFT, 1)
	SiegeWarfare.update(world, world.siege)
	assert_eq(world.siege.shots.size(), 1, "it slews past the old fixed firing sector")
	assert_true(tower.aim > 50)


func _world() -> SimWorld:
	var world := SimWorld.new(_db, 317, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, world.bounds)
	world.siege.auto_guns = true
	return world


func _tower(world: SimWorld, kind: StringName) -> SiegeTower:
	var tower := SiegeTower.new(0, _db.siege.towers[kind], 5)
	tower.set_ground(AT, world.siege.fortress)
	world.siege.works.towers.append(tower)
	return tower
