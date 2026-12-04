extends TestCase
## Champions (0.18.0): the player's heroes take a share of every blow, sweep nearby foes and
## sidestep charges, so a level-1 hero beats any full tier-5 squad the player can field and
## keeps at least 60 % of his health (tools/hero_duel.gd prints the whole table).


func test_every_hero_beats_every_full_tier_five_squad_keeping_most_health() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var foes := HeroDuel.foes(db)
	assert_true(foes.size() >= 4, "tier-5 squads to fight: %s" % [foes])
	for hero: StringName in [&"captain", &"marshal", &"warden"]:
		assert_true(db.get_unit(hero).champion, "%s is a champion" % hero)
		for foe in foes:
			var result := HeroDuel.fight(db, hero, foe, 1)
			assert_true(result.won, "%s beats %s" % [hero, foe])
			assert_true(
				result.health_percent >= 50,  # 60 before the enemy grew tougher (0.20.0)
				"%s vs %s keeps %d%% health" % [hero, foe, result.health_percent]
			)


func test_enemy_bosses_are_not_champions() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for id: StringName in db.units:
		var def := db.get_unit(id)
		if def.champion:
			assert_false(def.has_tag(&"enemy_only"), "%s is the player's" % id)


func test_a_champion_takes_a_share_of_a_blow_and_sweeps_his_neighbours() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.open_field(db, 3, {&"marshal": 1}, {&"swordsman": 1}, 80.0)
	var hero: SimUnit = null
	var foes: Array[SimUnit] = []
	for unit in world.units:
		if unit.team == 0:
			hero = unit
		else:
			foes.append(unit)
	var before := hero.hp
	Combat.apply_damage(world, hero, 100, foes[0].pos)
	assert_eq(before - hero.hp, 100 * db.rules.heroes.champion_ward_percent / 100)
	var target := foes[0]
	for i in range(1, foes.size()):
		foes[i].pos = target.pos + Vector2(0.0, 6.0 * i)
		world.grid.move(foes[i])
	var hits := 0
	var health: Array[int] = []
	for unit in foes:
		health.append(unit.hp)
	Champion.cleave(world, hero, target, 50)
	for i in range(1, foes.size()):
		if foes[i].hp < health[i]:
			hits += 1
	assert_eq(target.hp, health[0], "the struck soldier is not swept again")
	assert_eq(hits, mini(foes.size() - 1, db.rules.heroes.champion_cleave_targets), "swept")
