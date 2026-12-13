extends TestCase
## The attackers' stratagems (0.16.0): a counter-battery against the defenders' towers, ruses
## (a wave that wheels onto another section, splits in two or holds a hidden reserve) and the
## "Sulkhan's mercenaries!" event.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_battery_grows_with_the_towers_up_to_the_cap() -> void:
	var world := _world(4, 1)
	world.siege.towers.clear()  # the practice keep's own towers
	var director := world.commander
	assert_eq(EnemyBattery.wanted(world, director), 0, "no towers, no battery")
	var wall := world.siege.fortress
	world.siege.build_tower(0, &"crossbow")
	assert_eq(EnemyBattery.wanted(world, director), 0, "one tower draws none")
	world.siege.build_tower(2, &"crossbow")
	assert_eq(EnemyBattery.wanted(world, director), 1, "two towers: one engine (0.19.0)")
	for section in range(4, 9, 2):
		world.siege.build_tower(section, &"crossbow")
	assert_eq(world.siege.towers.size(), 5)
	assert_eq(EnemyBattery.wanted(world, director), 2, "five towers: two engines")
	for i in 4:
		var spot := Vector2(wall.x + 320.0, 120.0 + 130.0 * i)
		assert_true(world.siege.works.build_tower(spot, &"arrow") != null, "field tower %d" % i)
	assert_eq(EnemyBattery.wanted(world, director), 2, "nine towers: four, veterans bring two")
	var recruit := _world(4, 0)
	recruit.siege.towers.clear()
	for section in recruit.siege.fortress.segments:
		recruit.siege.build_tower(section.index, &"arrow")
	assert_eq(EnemyBattery.wanted(recruit, recruit.commander), 0, "recruits wait for wave 2")
	recruit.commander.waves = 1
	assert_eq(EnemyBattery.wanted(recruit, recruit.commander), 1)


func test_a_wave_brings_its_battery_inside_the_budget() -> void:
	var world := _world(8, 2)
	for section in world.siege.fortress.segments:
		world.siege.build_tower(section.index, &"cannon")
	world.step()
	var throwers := 0
	for engine in world.siege.machines:
		if EngineAim.shoots(engine):
			throwers += 1
	assert_true(throwers >= 1, "catapults or ballistas came")
	assert_true(world.commander.spent <= world.commander.budget)


## A playtest: two or three catapults in act 1 were too much to answer. One per siege in act 1,
## growing to three at most; the battery sends ballistas in the catapults' place.
func test_the_act_caps_catapults_and_the_battery_brings_ballistas() -> void:
	var world := _world(8, 2)
	for section in world.siege.fortress.segments:
		world.siege.build_tower(section.index, &"cannon")
	assert_true(EnemyBattery.wanted(world, world.commander) >= 3, "the battery wants catapults")
	var start := _db.story.start
	assert_eq(DataConvert.to_int(_db.story.nodes[start]["act"]), 1)
	CatapultQuota.configure(world, start)
	assert_eq(world.siege.catapult_quota.cap, 1, "act 1: one catapult")
	for i in 3 * SimWorld.TICK_RATE:
		world.step()
	assert_eq(_catapults(world), 1, "one catapult")
	for machine in world.siege.machines:
		machine.state = SiegeMachine.State.SPENT  # the catapult is burnt: no second one
	var waves := world.commander.waves
	world.commander.next_wave = world.tick + 1
	for i in 3 * SimWorld.TICK_RATE:
		world.step()
	assert_true(world.commander.waves > waves, "the next wave came")
	assert_eq(world.siege.catapult_quota.fielded, 1, "one catapult for the whole siege")
	var ballistas := 0
	for engine in world.siege.machines:
		ballistas += int(engine.profile.id == &"ballista")
	assert_true(ballistas >= 2, "ballistas took the catapults' place (%d)" % ballistas)
	var row := _db.story.nodes[start]
	var state := CampaignState.start(_db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = start
	assert_true(CampaignBattle.begin(state, false))
	var story := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_eq(story.siege.catapult_quota.cap, 1, "the story battle takes its act's cap")
	var caps := _db.rules.director.story_catapult_cap
	for act in range(1, caps.size()):
		assert_true(
			caps[act] >= caps[act - 1] and caps[act] <= 3, "act %d: %d" % [act + 1, caps[act]]
		)
	assert_eq(caps[caps.size() - 1], 3, "three at most in the last acts")


func test_ruses_are_rolled_per_wave_without_touching_the_combat_dice() -> void:
	var tried := 0
	for seed_value in 300:
		var world := _world(seed_value, 2)
		var dice := world.rng.state
		var director := world.commander
		var limit := director.ruses.prepare(world, director, 1000)
		assert_eq(world.rng.state, dice, "seed %d: combat dice untouched" % seed_value)
		if director.ruses.kind != AssaultRuses.Kind.NONE:
			tried += 1
		if director.ruses.kind == AssaultRuses.Kind.RESERVE:
			assert_eq(limit, 1000 - director.ruses.reserve_gold)
	var share := tried / 300.0
	assert_true(share > 0.45 and share < 0.65, "share %.2f, rules 55%%" % share)


func test_a_wheeling_wave_marches_on_a_decoy_then_turns() -> void:
	var world := _first_with(AssaultRuses.Kind.WHEEL)
	var ruses := world.commander.ruses
	assert_true(ruses.origin != ruses.target, "decoy and real target differ")
	assert_eq(world.commander.main_section, ruses.origin, "the wave was announced at the decoy")
	var marching := _lane_count(world, ruses.origin)
	assert_true(marching >= 3, "the wave marches on the decoy")
	_run_until_turned(world)
	assert_true(_lane_count(world, ruses.target) >= marching - 1, "the whole wave wheeled")
	assert_true(_said(world, "wheels"), "the player sees the turn")


func test_a_splitting_wave_sends_half_to_the_flank() -> void:
	var world := _first_with(AssaultRuses.Kind.SPLIT)
	var ruses := world.commander.ruses
	var marching := _lane_count(world, ruses.origin)
	var flank := _lane_count(world, ruses.target)  # a second front may already go there
	_run_until_turned(world)
	var turned := _lane_count(world, ruses.target) - flank
	assert_true(
		turned >= marching / 2 - 1 and turned <= marching / 2 + 2, "%d of %d" % [turned, marching]
	)
	assert_true(_said(world, "splits"))


func test_a_hidden_reserve_comes_later_on_the_weakest_section() -> void:
	var world := _first_with(AssaultRuses.Kind.RESERVE)
	var ruses := world.commander.ruses
	var held := ruses.reserve_gold
	assert_true(held > 0, "gold held back")
	var spent := world.commander.spent
	var squads := world.squads.size()
	while world.tick < ruses.reserve_at:
		world.step()
	world.step()
	assert_eq(ruses.reserve_gold, 0)
	assert_true(world.squads.size() > squads, "the reserve came")
	assert_true(world.commander.spent > spent and world.commander.spent <= spent + held)
	assert_true(_said(world, "hidden reserve"))


func test_mercenaries_come_free_with_four_swords_two_pikes_two_guns() -> void:
	var world := _world(12, 1)
	world.step()
	var spent := world.commander.spent
	var before := world.squads.size()
	var came := EnemyMercenaries.arrive(world, world.commander)
	assert_eq(came, 8)
	var kinds: Dictionary[StringName, int] = {}
	for index in range(before, world.squads.size()):
		var squad := world.squads[index]
		assert_eq(squad.team, 1)
		assert_true(squad.anchor.x > world.siege.fortress.x + 600.0, "enter where the waves do")
		kinds[squad.def.id] = kinds.get(squad.def.id, 0) + 1
	assert_eq(kinds.get(&"swordsman", 0), 4)
	assert_eq(kinds.get(&"pikeman", 0), 2)
	assert_eq(kinds.get(&"arquebusier", 0), 2)
	assert_eq(world.commander.spent, spent, "free of charge")
	assert_true(_said(world, "Sulkhan"))


func test_mercenaries_are_rolled_every_twelve_seconds_at_about_five_percent() -> void:
	var rules := _db.rules.stratagems
	assert_eq(rules.mercenary_period_ticks, 12 * SimWorld.TICK_RATE)
	assert_near(rules.mercenary_chance, 0.053, 0.0001)
	var world := _world(3, 1)
	var hits := 0
	var rolls := 6000
	for i in rolls:
		world.tick = (i + 1) * rules.mercenary_period_ticks
		if EnemyMercenaries.roll(world) < rules.mercenary_chance:
			hits += 1
	var share := hits / float(rolls)
	assert_true(share > 0.04 and share < 0.066, "share %.3f" % share)


func test_no_mercenary_roll_between_periods() -> void:
	var world := _world(3, 1)
	world.step()
	var before := world.squads.size()
	world.tick = world.db.rules.stratagems.mercenary_period_ticks + 1
	EnemyMercenaries.update(world, world.commander)
	assert_eq(world.squads.size(), before)


static func _catapults(world: SimWorld) -> int:
	var count := 0
	for engine in world.siege.machines:
		count += int(engine.profile.id == &"catapult")
	return count


func _world(seed_value: int, difficulty: int) -> SimWorld:
	return BattleSetup.from_replay(_db, BattleSetup.commander_replay(seed_value, difficulty, 0))


## The first seed whose first wave (oathbound) tries [param kind], after that wave is sent.
func _first_with(kind: AssaultRuses.Kind) -> SimWorld:
	for seed_value in 200:
		var world := _world(seed_value, 2)
		world.step()
		if world.commander.ruses.kind == kind:
			return world
	assert_true(false, "no seed tries %s" % AssaultRuses.NAMES[kind])
	return _world(0, 2)


func _run_until_turned(world: SimWorld) -> void:
	for i in SimWorld.TICK_RATE * 90:
		world.step()
		if world.commander.ruses.turned:
			return
	assert_true(false, "the wave never turned")


static func _lane_count(world: SimWorld, lane: int) -> int:
	var count := 0
	for id in world.commander.ruses.squads:
		var squad := world.get_squad(id)
		if squad != null and squad.is_alive() and squad.assault_lane == lane:
			count += 1
	return count


static func _said(world: SimWorld, words: String) -> bool:
	for line in world.siege.warning_log:
		if line.contains(words):
			return true
	return false


func test_wheeling_battery_can_decoy_nearby_without_collapsing_a_separate_front() -> void:
	var world := BattleSetup.from_replay(_db, BattleSetup.endless_replay(47, 1, 0))
	var director := world.commander
	var wall := world.siege.fortress
	director.main_section = wall.gate_index
	var next := wall.segments[wall.gate_index + 1]
	next.hp = 0
	assert_eq(director.weakest(world, director.main_section), next.index)
	assert_true(director.alternate_front(world) != next.index, "only a split needs distant lanes")
	director.ruses.prepare(world, director, 1500)
	assert_eq(director.ruses.kind, AssaultRuses.Kind.WHEEL)
	assert_eq(
		director.ruses.origin, next.index, "a decoy does not drag the engines across the front"
	)
	assert_eq(director.ruses.target, wall.gate_index)
