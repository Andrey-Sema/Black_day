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


# Playtest 0.26.0: a hero ringed by foes showed his path back but never left. On a move order
# he struck back at every blow and stood; on a retreat the foes standing in their blows
# hemmed him in. Now he leaves the fight and rides through the crowd on either order.
func test_a_hero_ringed_by_foes_leaves_on_a_move_or_retreat_order() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	for retreat: bool in [false, true]:
		var world := SimWorld.new(db, 7, BattleSetup.FIELD)
		world.morale = BattleMorale.new()
		var centre := Vector2(1500, 500)
		var hero := world.spawn_squad(&"captain", 0, centre, Vector2.RIGHT)
		for i in 4:
			var at := centre + Vector2.RIGHT.rotated(TAU * i / 4.0 + 0.4) * 60.0
			world.spawn_squad(&"militia", 1, at, (centre - at).normalized())
		for unused in SimWorld.TICK_RATE * 3:
			world.step()
		var start := hero.members[0].pos
		var away := Vector2(900, 500)
		var ids := PackedInt32Array([hero.id])
		var order: SimCommand = (
			RetreatCommand.create(world.tick, ids, away)
			if retreat
			else MoveCommand.create(world.tick, ids, away)
		)
		order.apply(world)
		for unused in SimWorld.TICK_RATE * 20:
			world.step()
		var moved := start.distance_to(hero.members[0].pos)
		assert_true(moved > 200.0, "%s: the hero got out (%.0f px)" % [order.get_kind(), moved])
		assert_true(hero.members[0].is_alive())
		assert_empty(world.validate())
	# Refugees still slip through, and nobody else does.
	var field := SimWorld.new(db, 7, BattleSetup.FIELD)
	var line := field.spawn_squad(&"swordsman", 0, Vector2(700, 300), Vector2.RIGHT)
	assert_false(Movement.slips(field, line.members[0]))
	var lone := field.spawn_squad(&"captain", 0, Vector2(700, 600), Vector2.RIGHT)
	assert_false(Movement.slips(field, lone.members[0]), "a hero without an order holds")
