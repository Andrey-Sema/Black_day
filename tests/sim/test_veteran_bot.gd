extends TestCase
## The veteran survey bot (tests/story_bot.gd, difficulty_survey --bot=veteran): it hires a
## hero, uses his ability in a crowd, sends its reserve at enemies inside the walls and keeps
## less gold back than the plain bot.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_veteran_hires_a_hero_and_keeps_less_gold() -> void:
	var plain := _first_scene()
	var veteran := _first_scene()
	StoryBot.prepare(db, plain)
	StoryBot.prepare(db, veteran, false, true)
	assert_true(_has_hero(veteran), "the veteran leads with a hero")
	assert_true(veteran.gold <= plain.gold, "%d against %d" % [veteran.gold, plain.gold])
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
