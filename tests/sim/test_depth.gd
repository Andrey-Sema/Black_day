extends TestCase
## Boss phases, faction doctrines and hero perks (rules.json sections bosses/traits/heroes).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_boss_enrages_once_below_threshold_and_roars() -> void:
	var world := _battle("barons")
	var at := Vector2(1500, 300)
	var boss := world.spawn_squad(&"baron_general", 1, at, Vector2.LEFT)
	var defenders := world.spawn_squad(&"swordsman", 0, at + Vector2(-90, 0), Vector2.RIGHT)
	var leader := boss.members[0]
	var normal := BossTactics.attack_interval(world, leader, boss)
	BossTactics.update(world)
	assert_false(boss.enraged, "healthy boss stays calm")
	leader.hp = leader.def.max_hp * db.rules.bosses.enrage_hp_percent / 100
	BossTactics.update(world)
	assert_true(boss.enraged)
	assert_eq(defenders.shock, db.rules.bosses.enrage_shock)
	assert_true(BossTactics.attack_interval(world, leader, boss) < normal)
	BossTactics.update(world)
	assert_eq(defenders.shock, db.rules.bosses.enrage_shock, "the roar happens once")


func test_dragon_breath_scorches_a_line_and_waits_for_cooldown() -> void:
	var world := _battle("beasts")
	var dragon := world.spawn_squad(&"dragon", 1, Vector2(1500, 300), Vector2.LEFT)
	var in_line := world.spawn_squad(&"militia", 0, Vector2(1380, 300), Vector2.RIGHT)
	var aside := world.spawn_squad(&"militia", 0, Vector2(1380, 520), Vector2.RIGHT)
	var full := in_line.members[0].def.max_hp
	world.tick = 10
	BossTactics.update(world)
	var burned := 0
	for unit in in_line.members:
		burned += 1 if unit.hp < full else 0
	assert_true(burned > 0, "soldiers on the line burn")
	for unit in aside.members:
		assert_eq(unit.hp, full, "soldiers off the line are spared")
	assert_eq(dragon.ability_ready, 10 + db.rules.bosses.breath_ticks)
	var breaths := world.events.filter(
		func(event: SimEvent) -> bool: return event.type == SimEvent.Type.BREATH
	)
	assert_eq(breaths.size(), 1)
	var hp := in_line.members[0].hp
	world.tick += 1
	BossTactics.update(world)
	assert_eq(in_line.members[0].hp, hp, "no second breath before the cooldown")


func test_enraged_necromancer_boss_raises_a_burst_of_dead() -> void:
	var world := _battle("undead")
	var at := Vector2(1500, 300)
	var lord := world.spawn_squad(&"grave_lord", 1, at, Vector2.LEFT)
	for i in 5:
		world.add_corpse(SimCorpse.new(at + Vector2(10 * i, 0), db.get_unit(&"militia"), 0, 0))
	lord.members[0].hp = 1
	BossTactics.update(world)
	assert_eq(world.front.raised, db.rules.bosses.raise_burst)
	assert_eq(world.corpses.size(), 5 - db.rules.bosses.raise_burst)


func test_each_faction_has_its_own_doctrine() -> void:
	var traits := db.rules.traits
	var empire := _battle("empire")
	var gunner := empire.spawn_squad(&"musketeer", 1, Vector2(1500, 300), Vector2.LEFT)
	var ally := empire.spawn_squad(&"musketeer", 0, Vector2(900, 300), Vector2.RIGHT)
	assert_near(
		FactionDoctrine.spread_factor(empire, gunner.members[0]), traits.empire_drill_spread
	)
	assert_near(FactionDoctrine.spread_factor(empire, ally.members[0]), 1.0)

	var horde := _battle("horde")
	var raider := horde.spawn_squad(&"orc_raider", 1, Vector2(1500, 300), Vector2.LEFT).members[0]
	assert_near(FactionDoctrine.speed_factor(horde, raider), 1.0)
	raider.hp = raider.def.max_hp * traits.horde_frenzy_hp_percent / 100
	assert_near(FactionDoctrine.speed_factor(horde, raider), traits.horde_frenzy_speed)

	var undead := _battle("undead")
	assert_eq(
		undead.front.raise_limit(undead), db.rules.front.raise_limit + traits.undead_raise_bonus
	)
	assert_eq(empire.front.raise_limit(empire), db.rules.front.raise_limit)

	var beasts := _battle("beasts")
	var troll := beasts.spawn_squad(&"troll", 1, Vector2(1500, 300), Vector2.LEFT)
	assert_eq(FactionDoctrine.fear_pressure(beasts, troll), traits.beasts_terror_pressure)
	assert_eq(FactionDoctrine.fear_pressure(horde, troll), db.rules.morale.fear_pressure)

	var barons := _battle("barons")
	var mercenaries := barons.spawn_squad(&"swordsman", 1, Vector2(1500, 300), Vector2.LEFT)
	barons.tick = 1
	assert_eq(FactionDoctrine.resolve_bonus(barons, mercenaries), traits.barons_pay_resolve)
	barons.tick = traits.barons_pay_ticks + 1
	assert_eq(FactionDoctrine.resolve_bonus(barons, mercenaries), 0)
	assert_eq(FactionDoctrine.trait_name("undead"), "Endless ranks")


func test_hero_perks_unlock_with_level() -> void:
	var heroes := db.rules.heroes
	var world := _battle("barons")
	var captain := world.spawn_squad(&"captain", 0, Vector2(700, 300), Vector2.RIGHT)
	var line := world.spawn_squad(&"swordsman", 0, Vector2(700, 360), Vector2.RIGHT)
	var command := heroes.command_resolve  # from the first level, his own squad included
	captain.hero_level = heroes.veteran_level - 1
	assert_eq(Leadership.resolve_bonus(world, captain), command)
	assert_eq(Leadership.resolve_bonus(world, line), command)
	captain.hero_level = heroes.veteran_level
	assert_eq(Leadership.resolve_bonus(world, captain), heroes.veteran_resolve + command)
	assert_eq(Leadership.resolve_bonus(world, line), command)
	captain.hero_level = heroes.legend_level
	assert_eq(Leadership.resolve_bonus(world, line), heroes.legend_aura_resolve + command)
	assert_eq(
		Leadership.perks(heroes, heroes.legend_level), PackedStringArray(["Steady", "Legend"])
	)


func test_living_boss_commands_nearby_allies() -> void:
	var world := _battle("empire")
	var guard := world.spawn_squad(&"imperial_guard", 1, Vector2(1500, 300), Vector2.LEFT)
	assert_eq(Leadership.resolve_bonus(world, guard), 0)
	world.spawn_squad(&"imperial_marshal", 1, Vector2(1520, 330), Vector2.LEFT)
	# The boss is a hero too: his command aura comes with the boss's.
	var expected := db.rules.bosses.command_resolve + db.rules.heroes.command_resolve
	assert_eq(Leadership.resolve_bonus(world, guard), expected)


func test_dragon_boss_battle_is_deterministic() -> void:
	var first := _run_dragon_battle()
	var second := _run_dragon_battle()
	assert_eq(first, second)


func _run_dragon_battle() -> int:
	var world := _battle("beasts", true)
	world.spawn_squad(&"dragon", 1, Vector2(1450, 250), Vector2.LEFT)
	for i in 30 * SimWorld.TICK_RATE:
		world.step()
	return world.checksum()


func _battle(faction: String, boss: bool = false) -> SimWorld:
	var state := CampaignState.start(db, 23, 1, 0)
	var replay := CampaignBattle.scenario(state, db)
	var settings: Dictionary = replay.setup["campaign"]
	settings.merge(
		{
			"faction": faction,
			"weather": "clear",
			"terrain": "plain",
			"objective": "boss" if boss else "hold",
			"boss": boss
		}
	)
	return BattleSetup.from_replay(db, replay)
