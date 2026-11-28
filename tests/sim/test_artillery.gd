extends TestCase
## Heavy emplacements and the attacker's equivalents share physical ammunition.

const AMMO := SiegeShot.Payload
var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_defensive_catapult_lobs_rock_while_ballista_fires_a_heavy_bolt() -> void:
	var world := SimWorld.new(db, 52, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	siege.build_tower(1, &"catapult")
	siege.build_tower(11, &"ballista")
	var catapult := siege.tower_on(1)
	var ballista := siege.tower_on(11)
	var impact := catapult.point(siege.fortress) + Vector2(195, 0)
	var near := world.spawn_squad(&"wight", 1, impact, Vector2.LEFT, 1).members[0]
	var other := world.spawn_squad(&"wight", 1, impact + Vector2(0, 45), Vector2.LEFT, 1).members[0]
	var far := ballista.point(siege.fortress) + Vector2(270, 0)
	var bolt_target := world.spawn_squad(&"wight", 1, far, Vector2.LEFT, 1).members[0]
	world.supplies = BattleSupplies.new({"powder": 0, "mana": 0}, db.rules.economy)
	SiegeWarfare.update(world, siege)
	assert_eq(siege.shots.size(), 2)
	var rock := siege.shots[0]
	var bolt := siege.shots[1]
	assert_eq(rock.payload, AMMO.STONE)
	assert_true(rock.lob)
	assert_eq(rock.radius, catapult.profile.splash)
	assert_eq(bolt.payload, AMMO.HEAVY_BOLT)
	assert_false(bolt.lob)
	assert_eq(bolt.source_site, ballista.site)
	assert_true(SiegeFlightArt.muzzle_offset(siege, rock).length() > 20.0)
	assert_true(SiegeFlightArt.muzzle_offset(siege, bolt).length() > 15.0)
	for shot: SiegeShot in [rock, bolt]:
		var tower: SiegeTower = siege.towers[shot.source_site]
		var foot := MarchFortress.site_at(siege.fortress, tower.site)
		var model := TowerArt.artillery_model(tower.profile.id)
		var muzzle := SiegeFlightArt.muzzle_offset(siege, shot)
		assert_true(
			SiegeFlightArt.flight(shot, shot.start_tick, muzzle).is_equal_approx(
				TowerArt.launch_point(foot, tower, model)
			)
		)
	assert_eq(
		SiegeFlightArt.flight(rock, rock.hit_tick, Vector2(50, 90)), BattleSpace.project(rock.point)
	)
	world.tick = maxi(rock.hit_tick, bolt.hit_tick)
	SiegeWarfare.update(world, siege)
	assert_eq(world.supplies.powder, 0)
	assert_true(near.hp < near.def.max_hp and other.hp < other.def.max_hp)
	assert_eq(bolt_target.hp, bolt_target.def.max_hp - ballista.profile.damage)


func test_enemy_engines_emit_the_same_stone_bolt_and_cannonball_models() -> void:
	var world := SimWorld.new(db, 53, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	var kinds: Array[StringName] = [&"catapult", &"ballista", &"bombard", &"trebuchet"]
	var expected := [AMMO.STONE, AMMO.HEAVY_BOLT, AMMO.CANNONBALL, AMMO.STONE]
	for i in kinds.size():
		var section := siege.fortress.segments[i]
		var machine := siege.add_machine(kinds[i], i, siege.fortress.face(section, 1, 600))
		machine.state = SiegeMachine.State.WORK
		machine.ready_at = world.tick
	SiegeWarfare.update(world, siege)
	assert_eq(siege.shots.size(), expected.size())
	for i in expected.size():
		assert_eq(siege.shots[i].team, 1)
		assert_eq(siege.shots[i].payload, expected[i])


func test_soldiers_keep_their_ammunition_when_targeting_siege_engines() -> void:
	var world := SimWorld.new(db, 54, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	var engine := siege.add_machine(&"ram", 4, Vector2(1370, 500))
	var shooters: Array[StringName] = [&"archer", &"arquebusier", &"frost_mage"]
	var expected := [AMMO.ARROW, AMMO.BULLET, AMMO.FROST]
	for i in shooters.size():
		var unit := (
			world.spawn_squad(shooters[i], 0, Vector2(1100, 500), Vector2.RIGHT, 1).members[0]
		)
		SiegeOrders._shoot_engine(world, siege, unit, engine)
		assert_eq(siege.shots[i].payload, expected[i])
