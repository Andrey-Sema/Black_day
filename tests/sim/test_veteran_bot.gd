extends TestCase
## The veteran survey bot (tests/story_bot.gd, difficulty_survey --bot=veteran): it hires a
## hero, uses his ability in a crowd, sends its reserve at enemies inside the walls and
## keeps a food-and-repair reserve instead of buying everything it can.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_veteran_hires_a_hero_and_reserves_food() -> void:
	var veteran := _first_scene()
	var start_gold := veteran.gold
	StoryBot.prepare(db, veteran, false, true)
	assert_true(_has_hero(veteran), "the veteran leads with a hero")
	assert_true(veteran.gold >= TownLife.food_cost(veteran), "food is not a luxury")
	assert_true(veteran.gold < start_gold, "the bot still spends on defence")
	var again := veteran.roster.size()
	StoryBot.prepare(db, veteran, false, true)
	var heroes := 0
	for squad in veteran.roster:
		heroes += int(db.get_unit(StringName(str(squad["kind"]))).has_tag(&"hero"))
	assert_eq(heroes, 1, "one hero, not one a day (%d squads before)" % again)


func test_the_veteran_hero_strikes_when_enemies_crowd_him() -> void:
	var world := BattleSetup.open_field(db, 3, {&"marshal": 1}, {&"swordsman": 2}, 700.0)
	var hero: SimSquad = world.squads[0]
	assert_true(hero.def.has_tag(&"hero"))
	StoryBot.use_heroes(world)
	world.step()
	assert_true(hero.support_ready <= world.tick, "nobody near yet: the ability waits")
	var used := false
	for i in SimWorld.TICK_RATE * 40:
		StoryBot.use_heroes(world)
		world.step()
		if hero.support_ready > world.tick:
			used = true
			break
	assert_true(used, "the ability fired once the enemy closed in")


func test_the_veteran_sends_its_reserve_at_intruders() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(11, 1, 0))
	var fortress := world.siege.fortress
	var reserve: SimSquad = null
	var intruder: SimSquad = null
	while world.tick < SimWorld.TICK_RATE * 60 and _enemies(world) == 0:
		world.step()
	for squad in world.squads:
		var idle := squad.order == SimSquad.Order.NONE and squad.wall_section < 0
		if squad.team == 0 and idle and reserve == null and not squad.def.is_ranged():
			reserve = squad
		elif squad.team == 1 and intruder == null and not squad.members.is_empty():
			intruder = squad
	assert_true(reserve != null and intruder != null, "a reserve and an enemy squad")
	StoryBot.stop_breaches(world)
	world.step()
	assert_true(reserve.order != SimSquad.Order.ATTACK, "nobody inside: the reserve stays")
	var inside := Vector2(fortress.x - 160.0, reserve.anchor.y)
	var shift := inside - intruder.anchor
	for unit in intruder.members:
		unit.pos += shift
		world.grid.move(unit)
	intruder.anchor = inside
	StoryBot.stop_breaches(world)
	world.step()
	assert_eq(reserve.order, SimSquad.Order.ATTACK)
	assert_eq(reserve.order_target_id, intruder.id)


## A raid or any battle without a front (no boss engine) used to stop focus_threat with an
## error, so the veteran never turned its shooters on engines there.
func test_the_shooters_focus_an_engine_without_a_front() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.commander_replay(11, 1, 0))
	world.front = null
	var engine: SiegeMachine = null
	while world.tick < SimWorld.TICK_RATE * 120 and engine == null:
		world.step()
		for machine in world.siege.machines:
			if machine.active() and engine == null:
				engine = machine  # the first at work: focus_threat's pick without a boss
	assert_true(engine != null, "an engine came")
	var section := engine.target_section
	var shooters: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team == 0 and squad.def.is_ranged() and squad.wall_section >= 0:
			squad.wall_section = section  # stand where the engine works
			shooters.append(squad)
	assert_false(shooters.is_empty())
	StoryBot.focus_threat(world)
	world.step()
	assert_true(world.siege.tasks.has(shooters[0].id), "the shooters go for the engine")


func test_the_veteran_sends_only_the_nearest_reserve() -> void:
	var world := _fixture_world()
	var wall := world.siege.fortress
	var origin := Vector2(wall.x - 140.0, wall.segments[wall.gate_index].center())
	var distant := world.spawn_squad(&"spearman", 0, origin + Vector2(0.0, -130.0), Vector2.RIGHT)
	var nearby := world.spawn_squad(&"spearman", 0, origin, Vector2.RIGHT)
	var intruder := world.spawn_squad(&"militia", 1, origin + Vector2(40.0, 0.0), Vector2.LEFT)
	world.spawn_squad(&"militia", 1, origin + Vector2(150.0, 0.0), Vector2.LEFT)
	VeteranCampaignBot.intercept(world)
	world.step()
	assert_eq(nearby.order_target_id, intruder.id)
	assert_eq(distant.order, SimSquad.Order.NONE)


func test_the_veteran_pushes_a_landed_ladder_instead_of_shooting_it() -> void:
	var world := _fixture_world()
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.segments[wall.gate_index - 1]
	var at := wall.center(section)
	var archer := world.spawn_squad(&"archer", 0, at, Vector2.RIGHT, 4)
	assert_true(siege.mount(world, archer, section))
	var crossbow := siege.add_machine(&"trebuchet", section.index, at + Vector2(700.0, 0.0))
	crossbow.state = SiegeMachine.State.WORK
	var ladder := siege.add_machine(&"ladder", section.index, wall.face(section, 1, 1.0))
	ladder.state = SiegeMachine.State.ACCESS
	VeteranCampaignBot.engines(world)
	world.step()
	assert_true(crossbow.active(), "out-of-range artillery is not chosen")
	assert_false(ladder.active(), "the rampart defenders pushed the ladder off")


func test_the_veteran_repairs_breaches_before_buying_works() -> void:
	var state := _first_scene()
	var walls: Array = state.fort["walls"]
	var edge := walls.size() - 1
	walls[edge] = 0
	# A new fortress has a cannon and arquebusiers. Neither belongs in a bow-only test.
	var towers: Dictionary = state.fort["towers"]
	for site: String in towers.keys():
		if str(towers[site]["kind"]) == "cannon":
			towers.erase(site)
	state.roster = state.roster.filter(
		func(row: Dictionary) -> bool:
			return not db.get_unit(StringName(str(row["kind"]))).has_tag(&"gunpowder")
	)
	assert_false(VeteranCampaignBot._uses_powder(db, state))
	var initial_powder := state.powder
	StoryBot.prepare(db, state, false, true)
	var repaired: Array = state.fort["walls"]
	assert_true(
		DataConvert.to_int(repaired[edge]) > 0, "even a breach away from the gate is closed"
	)
	assert_eq(state.powder, initial_powder, "a bow garrison saves the powder shipment")


func test_the_veteran_resupplies_actual_powder_users_at_the_new_capacity() -> void:
	var state := _first_scene()
	assert_true(VeteranCampaignBot._uses_powder(db, state))
	var before := state.powder
	assert_true(before < state.powder_cap() / 2)
	StoryBot.prepare(db, state, false, true)
	assert_eq(state.powder, before + state.powder_shipment())


func _fixture_world() -> SimWorld:
	var world := SimWorld.new(db, 71, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(db.siege, BattleSetup.FIELD)
	return world


func _first_scene() -> CampaignState:
	var id := db.story.order[0]
	var row := db.story.nodes[id]
	var state := CampaignState.start(
		db,
		DataConvert.to_int(row["seed"]),
		DataConvert.to_int(row["difficulty"]),
		DataConvert.to_int(row["oaths"])
	)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	return state


func _enemies(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(squad.team == 1 and not squad.members.is_empty())
	return count


func _has_hero(state: CampaignState) -> bool:
	for squad in state.roster:
		if db.get_unit(StringName(str(squad["kind"]))).has_tag(&"hero"):
			return true
	return false


func test_the_veteran_repairs_a_rear_gate_and_ignores_enemies_outside_it() -> void:
	var state := _first_scene()
	var bounds := db.siege.march_field()
	var world := SimWorld.new(db, 21, bounds)
	world.siege = SiegeBattle.new(db.siege, bounds)
	var wall := world.siege.fortress
	var gate: SiegeSegment
	for section in wall.ring.pieces:
		if section.gate:
			gate = section
			break
	assert_true(gate != null)
	if gate == null:
		return
	var perimeter: Array = state.fort["perimeter"]
	var local := gate.index - wall.segments.size()
	perimeter[local] = 0
	VeteranCampaignBot.prepare(db, state)
	assert_true(DataConvert.to_int((state.fort["perimeter"] as Array)[local]) > 0)
	var inside := wall.face(gate, 0, 105.0)
	var outside := wall.face(gate, 1, 65.0)
	var reserve := world.spawn_squad(&"spearman", 0, inside, Vector2.LEFT)
	world.spawn_squad(&"militia", 1, outside, Vector2.RIGHT)
	VeteranCampaignBot.intercept(world)
	world.step()
	assert_eq(reserve.order_target_id, -1, "the reserve does not charge through the rear wall")


func test_the_veteran_uses_a_reachable_reserve_behind_closed_walls() -> void:
	var world := _fixture_world()
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var blocked := world.spawn_squad(&"spearman", 0, wall.face(gate, 1, 30.0), Vector2.RIGHT)
	var reachable := world.spawn_squad(&"spearman", 0, wall.face(gate, 0, 285.0), Vector2.RIGHT)
	var intruder := world.spawn_squad(&"militia", 1, wall.face(gate, 0, 40.0), Vector2.LEFT)
	VeteranCampaignBot.intercept(world)
	world.step()
	assert_eq(reachable.order_target_id, intruder.id)
	assert_eq(blocked.order, SimSquad.Order.NONE, "closest is across a closed gate")
