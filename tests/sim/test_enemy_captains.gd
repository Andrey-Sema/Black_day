extends TestCase
## Enemy captains (0.15.0): how often they come, that the roll happens once per assault with
## its own generator, that they and their escort are paid from the wave's gold, and what each
## kind does in battle.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_ordinary_assaults_bring_a_captain_about_two_times_in_five() -> void:
	var brought := 0
	for seed_value in 400:
		var world := _world(seed_value, 1)
		EnemyCaptains.plan(world, world.commander)
		assert_true(world.commander.captain_kinds.size() <= 1)
		brought += world.commander.captain_kinds.size()
	var share := brought / 400.0
	assert_true(share > 0.33 and share < 0.47, "share %.2f, rules 40%%" % share)


func test_hard_assaults_bring_two_captains_and_sometimes_two_more() -> void:
	var extra := 0
	for seed_value in 400:
		var world := _world(seed_value, 2)
		EnemyCaptains.plan(world, world.commander)
		var planned := world.commander.captain_kinds.size()
		assert_true(planned == 2 or planned == 4, "planned %d" % planned)
		assert_eq(world.commander.captain_waves[0], 0, "the first two from the start")
		assert_eq(world.commander.captain_waves[1], 0)
		extra += int(planned == 4)
	var share := extra / 400.0
	assert_true(share > 0.14 and share < 0.26, "extra share %.2f, rules 20%%" % share)


func test_the_roll_happens_once_per_assault_and_leaves_the_combat_dice_alone() -> void:
	var world := _world(77, 2)
	var dice := world.rng.state
	EnemyCaptains.plan(world, world.commander)
	var planned := world.commander.captain_kinds.duplicate()
	world.commander.waves = 1
	EnemyCaptains.plan(world, world.commander)
	assert_eq(world.commander.captain_kinds, planned, "not rolled again for the next wave")
	assert_eq(world.rng.state, dice, "the battle's generator was not touched")


func test_captains_come_with_an_escort_inside_the_wave_budget() -> void:
	for seed_value in 12:
		var world := _world(seed_value, 2)
		world.step()
		var commander := world.commander
		assert_true(commander.spent <= commander.budget, "gold")
		var captains := 0
		for squad in world.squads:
			if squad.team == 1 and squad.def.has_tag(&"captain"):
				captains += 1
				var escort := world.get_squad(squad.escort_id)
				assert_true(escort != null and escort.def.id == &"swordsman", "barons' escort")
		assert_true(captains >= 1, "seed %d: a hard assault starts with captains" % seed_value)


func test_a_wave_with_captains_is_no_larger_in_gold() -> void:
	var with_captains := _world(5, 2)
	var plain := _world(5, 2)
	plain.commander.captain_assault = 0  # planned: nobody
	with_captains.step()
	plain.step()
	# The first wave's gold is the budget's share for one wave; captains come out of it.
	var share := with_captains.commander.budget / with_captains.commander.wave_count
	assert_true(
		with_captains.commander.spent <= share, "%d of %d" % [with_captains.commander.spent, share]
	)
	assert_true(plain.commander.spent <= share)
	assert_true(with_captains.squads.size() <= plain.squads.size() + 2)


func test_each_faction_sends_its_own_escort_and_look() -> void:
	var world := _world(3, 2)
	world.front = Battlefront.new(
		_db,
		{"faction": "horde", "weather": "clear", "terrain": "plain", "objective": "hold"},
		false
	)
	assert_eq(EnemyCaptains.faction_look(world), 2)
	assert_eq(str(EnemyCaptains.faction_row(world)["retinue"]), "orc_raider")
	for kind in EnemyCaptains.faction_captains(world):
		assert_true(_db.get_unit(kind).has_tag(&"captain"))


func test_a_war_cry_steadies_the_squads_around_the_captain() -> void:
	var world := _field()
	var captain := world.spawn_squad(&"war_captain", 1, Vector2(900, 400), Vector2.LEFT)
	var near := world.spawn_squad(&"swordsman", 1, Vector2(950, 450), Vector2.LEFT)
	var broken := world.spawn_squad(&"militia", 1, Vector2(960, 350), Vector2.LEFT)
	near.shock = 30
	EnemyCaptains.war_cry(world, broken)
	assert_eq(near.shock, 30 - _db.rules.captains.cry_shock)
	assert_true(captain.ability_ready > world.tick, "then the cry rests")
	near.shock = 30
	EnemyCaptains.war_cry(world, broken)
	assert_eq(near.shock, 30)


func test_a_shield_captain_lets_routed_attackers_rally() -> void:
	var world := _field()
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	var broken := world.spawn_squad(&"swordsman", 1, Vector2(1500, 400), Vector2.LEFT)
	broken.routed = true
	broken.rallies = _db.rules.troops.rally_limit
	assert_false(BattleMorale.may_rally(world, broken), "their own rallies are spent")
	world.spawn_squad(&"shield_captain", 1, Vector2(1560, 420), Vector2.LEFT)
	assert_true(BattleMorale.may_rally(world, broken), "beside a shield captain once more")
	broken.rallies += _db.rules.captains.bulwark_rallies
	assert_false(BattleMorale.may_rally(world, broken), "and only so many")


func test_a_drill_captain_focuses_the_squads_around_him() -> void:
	var world := _field()
	var captain := world.spawn_squad(&"drill_captain", 1, Vector2(900, 400), Vector2.LEFT)
	var line := world.spawn_squad(&"swordsman", 1, Vector2(950, 420), Vector2.LEFT)
	var far := world.spawn_squad(&"swordsman", 1, Vector2(1600, 420), Vector2.LEFT)
	captain.target_squad_id = 42
	assert_eq(EnemyCaptains.focus(world, line), 42)
	assert_eq(EnemyCaptains.focus(world, far), -1)


func test_a_second_captain_softens_the_fall_of_the_first() -> void:
	var world := _field()
	var first := world.spawn_squad(&"drill_captain", 1, Vector2(900, 400), Vector2.LEFT)
	var near := world.spawn_squad(&"swordsman", 1, Vector2(950, 420), Vector2.LEFT)
	var alone := _field()
	alone.spawn_squad(&"drill_captain", 1, Vector2(900, 400), Vector2.LEFT)
	var lonely := alone.spawn_squad(&"swordsman", 1, Vector2(950, 420), Vector2.LEFT)
	world.spawn_squad(&"shield_captain", 1, Vector2(1000, 470), Vector2.LEFT)
	Combat.apply_damage(world, first.members[0], 9999, Vector2(800, 400))
	Combat.apply_damage(alone, alone.squads[0].members[0], 9999, Vector2(800, 400))
	BattleMorale.leader_losses(world)
	BattleMorale.leader_losses(alone)
	assert_true(lonely.shock > 0)
	assert_eq(near.shock, roundi(lonely.shock * _db.rules.captains.chain_share))


func _world(seed_value: int, difficulty: int) -> SimWorld:
	return BattleSetup.from_replay(_db, BattleSetup.commander_replay(seed_value, difficulty, 0))


func _field() -> SimWorld:
	var world := SimWorld.new(_db, 9, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	return world
