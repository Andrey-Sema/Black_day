extends TestCase


func _story_world(db: GameDB, id: String) -> SimWorld:
	var row := db.story.nodes[id]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	assert_true(CampaignBattle.begin(state, false), id)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_story_water_uses_the_real_ford_moat_and_harbour() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var ford := _story_world(db, "sable_ford")
	var port := _story_world(db, "chalk_port")
	var wall := ford.siege.fortress
	var gate_y := wall.segments[wall.gate_index].center()
	assert_true(ford.water != null)
	assert_true(ford.water.wet(Vector2(Battlefront.FORD_X, gate_y - 110.0), 0.0))
	assert_false(ford.water.wet(Vector2(Battlefront.FORD_X, gate_y), 14.0))
	var moat_x := wall.x + ford.front.front_rules.river_near + 20.0
	assert_true(ford.water.wet(Vector2(moat_x, gate_y + 135.0), 0.0))
	assert_false(ford.water.wet(Vector2(moat_x, gate_y), 14.0))
	assert_true(port.water.wet(port.bounds.end - Vector2(50.0, 50.0), 0.0))
	for world: SimWorld in [ford, port]:
		for unit in world.units:
			if not unit.def.flyer and unit.z <= 0.0:
				assert_false(world.water.wet(unit.pos, unit.def.radius), "dry story deployment")


func test_swept_water_collision_and_spawn() -> void:
	var world := _world()
	var from := Vector2(250.0, 110.0)
	var to := Vector2(680.0, 110.0)
	var radius := 15.0
	var clipped := world.water.step(from, to, radius)
	assert_true(clipped.x < 400.0 - radius, "long move cannot jump the river")
	var squad := world.spawn_squad(&"gendarme", 0, Vector2(427, 110), Vector2.RIGHT)
	for member in squad.members:
		assert_false(world.water.wet(member.pos, member.def.radius), "land spawn")
	var air := world.spawn_squad(&"wyvern", 1, Vector2(427, 110), Vector2.LEFT)
	assert_true(world.water.wet(air.anchor, 0.0), "flyers keep their spawn over water")


func test_ground_squad_takes_crossing_flyer_goes_straight() -> void:
	var world := _world()
	var start := Vector2(275.0, 95.0)
	var finish := Vector2(650.0, 95.0)
	var foot := world.spawn_squad(&"militia", 0, start, Vector2.RIGHT)
	var wing := world.spawn_squad(&"wyvern", 0, start, Vector2.RIGHT, 1)
	for squad: SimSquad in [foot, wing]:
		world.queue_command(MoveCommand.create(1, PackedInt32Array([squad.id]), finish))
	var flew_over := false
	var walked_through := false
	for tick in 700:
		world.step()
		for unit in foot.members:
			if world.water.wet(unit.pos, unit.def.radius):
				fail("ground unit entered the river on tick %d: %s" % [tick, unit.pos])
				return
			walked_through = walked_through or unit.pos.x > 462.0
		flew_over = flew_over or world.water.wet(wing.members[0].pos, 0.0)
	assert_true(walked_through, "squad crossed through the ford")
	assert_true(flew_over, "flyer crossed the deep part directly")
	assert_true(foot.anchor.distance_to(finish) < 10.0, "formation reached the far bank")
	assert_true(wing.anchor.distance_to(finish) < 10.0, "flying squad reached the destination")


func test_story_reinforcements_do_not_wade_in_deep_water() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for id: String in ["sable_ford", "chalk_port"]:
		var world := _story_world(db, id)
		var seen_enemy := false
		for tick in 600:
			world.step()
			for unit in world.units:
				seen_enemy = seen_enemy or unit.team == 1
				if (
					not unit.def.flyer
					and unit.z <= 0.0
					and world.water.wet(unit.pos, unit.def.radius)
				):
					fail("%s: wet ground soldier %d at tick %d: %s" % [id, unit.id, tick, unit.pos])
					return
		assert_true(seen_enemy, "an enemy wave spawned on %s" % id)


func test_port_detour_does_not_leave_the_playable_field() -> void:
	var water := FrontWater.new(Rect2(0, 0, 800, 600))
	water.add_area(Rect2(400, 350, 400, 250))
	var from := Vector2(350.0, 490.0)
	var to := Vector2(700.0, 325.0)
	var first := water.goal(from, to, 14.0)
	assert_true(first != from and first != to)
	assert_false(water.blocked(from, first, 14.0))
	assert_eq(water.goal(first, to, 14.0), to)


func _world() -> SimWorld:
	var field := Rect2(0, 0, 900, 600)
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 71, field)
	var water := FrontWater.new(field)
	water.add_band(400.0, 462.0, 300.0, 70.0)
	water.install(world)
	return world
