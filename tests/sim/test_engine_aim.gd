extends TestCase
## Enemy stone- and bolt-throwers hunt towers (EngineAim, 0.16.0): they shoot towers in reach
## before the wall, halt for towers on the field, move to reach a tower, keep struck towers from
## being repaired, and no tower falls to fewer than 3 hits or holds more than 14.

const ENGINES: Array[StringName] = [&"catapult", &"ballista", &"trebuchet", &"bombard"]

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_no_tower_falls_to_one_or_two_hits_nor_holds_sixteen() -> void:
	for id: StringName in db.siege.towers:
		var tower := SiegeTower.new(0, db.siege.towers[id], 100)
		for level: int in [1, 3]:
			tower.level = level
			var health := tower.max_hp(db.siege)
			for engine in ENGINES:
				var hits := ceili(float(health) / db.siege.machines[engine].tower_damage)
				assert_true(
					hits >= 3 and hits <= 15, "%s L%d vs %s: %d" % [id, level, engine, hits]
				)


func test_a_catapult_shoots_a_tower_in_reach_before_the_wall() -> void:
	var world := _world()
	var siege := world.siege
	var gate := siege.fortress.gate_index
	var own := siege.fortress.segments[gate + 1]
	var neighbour := siege.fortress.segments[gate]
	siege.build_tower(neighbour.index, &"arrow")
	var tower := siege.tower_on(neighbour.index)
	var engine := siege.add_machine(&"catapult", own.index, siege.fortress.face(own, 1, 470.0))
	var wall_before := own.hp
	for i in SimWorld.TICK_RATE * 40:
		world.step()
		if tower.hp <= 0:
			break
	assert_eq(tower.hp, 0, "the tower beside it fell")
	assert_eq(own.hp, wall_before, "no stone for the wall while the tower stood")
	assert_true(engine.shots >= 2, "it took more than one stone")


func test_an_engine_halts_for_a_tower_on_the_field_then_goes_on() -> void:
	var world := _world()
	var siege := world.siege
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	var spot := Vector2(siege.fortress.x + 900.0, section.center())
	var tower := siege.works.build_tower(spot, &"watch")
	assert_true(tower != null, "built on the field")
	var engine := siege.add_machine(
		&"ballista", section.index, siege.fortress.face(section, 1, 1300.0)
	)
	var halted := false
	for i in SimWorld.TICK_RATE * 60:
		world.step()
		if engine.state == SiegeMachine.State.WORK and tower.hp > 0:
			halted = true
			assert_true(engine.pos.distance_to(spot) <= engine.profile.reach + 1.0)
		if tower.hp <= 0:
			break
	assert_true(halted, "it stopped within reach of the field tower")
	assert_eq(tower.hp, 0, "and broke it")
	assert_true(siege.works.towers.has(tower), "ruins retain their paid site")
	assert_false(siege.works.solids().has(siege.works.tower_rect(tower)))
	# The enemy's engines roll at SideStats.engine_pace (0.20.0): give them the same road.
	for i in ceili(SimWorld.TICK_RATE * 30 / SideStats.engine_pace(world)):
		world.step()
	var stand := siege.fortress.face(section, 1, engine.profile.reach)
	assert_near(engine.pos.x, stand.x, 2.0, "then it rolled on to its firing point")


func test_it_answers_a_tower_that_hits_back_before_a_closer_watchtower() -> void:
	var world := _world()
	var siege := world.siege
	var gate := siege.fortress.gate_index
	var section := siege.fortress.segments[gate + 1]
	var engine := siege.add_machine(
		&"catapult", section.index, siege.fortress.face(section, 1, 470.0)
	)
	siege.build_tower(section.index, &"watch")
	siege.build_tower(gate, &"crossbow")
	var crossbow := siege.tower_on(gate)
	var aim := EngineAim.choose(siege, engine)
	assert_true(aim != null)
	assert_eq(aim.profile.id, &"crossbow", "the tower that reaches it first")
	assert_eq(engine.aim_site, crossbow.site)


func test_with_no_tower_in_reach_it_moves_to_one() -> void:
	var world := _world()
	var siege := world.siege
	var last := siege.fortress.segments.size() - 1
	siege.build_tower(last, &"cannon")
	var engine := siege.add_machine(
		&"catapult", 0, siege.fortress.face(siege.fortress.segments[0], 1, 470.0)
	)
	engine.state = SiegeMachine.State.WORK
	assert_true(EngineAim.choose(siege, engine) == null, "out of reach")
	assert_true(EngineAim.relocate(siege, engine))
	assert_eq(engine.target_section, last)
	assert_eq(engine.state, SiegeMachine.State.APPROACH)
	assert_eq(engine.aim_moves, 1)


func test_a_struck_tower_is_not_repaired_for_a_while() -> void:
	var world := _world()
	var siege := world.siege
	var section := siege.fortress.segments[siege.fortress.gate_index + 1]
	siege.build_tower(section.index, &"crossbow")
	var tower := siege.tower_on(section.index)
	EngineAim.strike(world, siege, tower, 100)
	var hurt := tower.hp
	siege.repair_tower(section, 50, world.tick)
	assert_eq(tower.hp, hurt, "no repairs under fire")
	var lock := roundi(siege.catalog.number("engine_hit_repair_lock") * SimWorld.TICK_RATE)
	siege.repair_tower(section, 50, world.tick + lock)
	assert_eq(tower.hp, hurt + 50, "mended once the fire stops")


func test_the_last_stone_tells_the_player() -> void:
	var world := _world()
	var siege := world.siege
	var section := siege.fortress.segments[1]
	siege.build_tower(section.index, &"watch")
	var tower := siege.tower_on(section.index)
	EngineAim.strike(world, siege, tower, tower.hp)
	assert_eq(tower.hp, 0)
	assert_true(siege.warning_log.size() > 0)
	assert_true(siege.warning_log[siege.warning_log.size() - 1].contains("fell"))


func _world() -> SimWorld:
	var world := SimWorld.new(db, 41, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	world.spawn_squad(&"militia", 0, Vector2(300.0, 300.0), Vector2.RIGHT)  # keeps the battle on
	return world
