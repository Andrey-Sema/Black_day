extends TestCase
## Critical hits (CriticalHits): chance by weapon and situation, damage past armour, shock.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_the_side_of_a_blow_follows_the_victims_facing() -> void:
	var at := Vector2(500, 300)
	assert_eq(CriticalHits.side(Vector2.RIGHT, at, at + Vector2(40, 0)), 1, "front")
	assert_eq(CriticalHits.side(Vector2.RIGHT, at, at + Vector2(0, 40)), 0, "flank")
	assert_eq(CriticalHits.side(Vector2.RIGHT, at, at + Vector2(-40, 5)), -1, "rear")


func test_flanks_rear_armour_elites_and_shields_move_the_chance() -> void:
	var world := SimWorld.new(db, 3, BattleSetup.FIELD)
	var rules := db.rules.combat
	var master := world.spawn_squad(&"swordmaster", 0, Vector2(400, 300), Vector2.RIGHT)
	var militia := world.spawn_squad(&"militia", 1, Vector2(470, 300), Vector2.LEFT)
	var blade := master.members[0]
	var victim := militia.members[0]
	var base := blade.def.crit_chance
	blade.pos = victim.pos + Vector2(-40, 0)  # in front of a squad that faces left
	assert_eq(CriticalHits.melee_chance(world, blade, victim), base)
	blade.pos = victim.pos + Vector2(0, 40)
	assert_eq(CriticalHits.melee_chance(world, blade, victim), base + rules.crit_flank)
	blade.pos = victim.pos + Vector2(40, 0)
	assert_eq(CriticalHits.melee_chance(world, blade, victim), base + rules.crit_rear)
	militia.routed = true
	assert_eq(
		CriticalHits.melee_chance(world, blade, victim),
		mini(rules.crit_cap, base + rules.crit_rear + rules.crit_broken),
		"a routed squad is cut down from behind"
	)
	var guard := world.spawn_squad(&"guard_pike", 1, Vector2(470, 600), Vector2.LEFT).members[0]
	blade.pos = guard.pos + Vector2(-40, 0)
	var armour := roundi(guard.def.armor * rules.crit_armor_guard)
	assert_eq(
		CriticalHits.melee_chance(world, blade, guard),
		maxi(0, base - armour - rules.crit_elite_guard),
		"armour and drill close the gaps"
	)
	var shield := world.spawn_squad(&"rondashier", 1, Vector2(470, 900), Vector2.LEFT).members[0]
	blade.pos = shield.pos + Vector2(-40, 0)
	assert_eq(CriticalHits.melee_chance(world, blade, shield), 0, "a shield meets the blow")
	blade.pos = shield.pos + Vector2(0, 40)
	assert_true(CriticalHits.melee_chance(world, blade, shield) > 0, "but not from the side")
	var mage := world.spawn_squad(&"fire_mage", 0, Vector2(300, 300), Vector2.RIGHT).members[0]
	assert_eq(mage.def.crit_chance, 0)
	assert_eq(CriticalHits.melee_chance(world, mage, victim), 0, "spells never crit")


func test_aimed_shots_gain_and_far_shots_lose() -> void:
	var world := SimWorld.new(db, 4, BattleSetup.FIELD)
	var rules := db.rules.combat
	var archer := world.spawn_squad(&"archer", 0, Vector2(400, 300), Vector2.RIGHT).members[0]
	var base := archer.def.crit_chance
	archer.still_ticks = 0
	assert_eq(CriticalHits.aim_chance(world, archer, 100.0), base)
	archer.still_ticks = rules.crit_aim_ticks
	assert_eq(CriticalHits.aim_chance(world, archer, 100.0), base + rules.crit_aimed)
	var far := archer.def.attack_range * 0.95
	assert_eq(CriticalHits.aim_chance(world, archer, far), (base + rules.crit_aimed) / 2)


func test_a_crit_hits_harder_and_slips_past_armour() -> void:
	var master := db.get_unit(&"swordmaster")
	var guard := db.get_unit(&"guard_pike")
	var normal := CombatRules.compute_damage(master, guard)
	var world := SimWorld.new(db, 5, BattleSetup.FIELD)
	var critical := CriticalHits.damage(world, master, guard)
	var pierce := 1.0 - (1.0 - master.armor_pierce) * (1.0 - db.rules.combat.crit_armor_ignore)
	var expected := maxi(1, roundi(master.damage * master.crit_mult - guard.armor * (1.0 - pierce)))
	assert_eq(critical, expected)
	assert_true(critical > roundi(normal * master.crit_mult), "armour counts for less")
	assert_eq(CombatRules.compute_damage(master, guard, 1.0, 0.0), normal, "plain hits unchanged")


func test_battles_produce_crits_that_shock_the_victims() -> void:
	var world := SimWorld.new(db, 6, BattleSetup.FIELD)
	world.spawn_squad(&"swordmaster", 0, Vector2(500, 300), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(620, 300), Vector2.LEFT)
	world.spawn_squad(&"fire_mage", 0, Vector2(300, 600), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(620, 600), Vector2.LEFT)
	world.spawn_squad(&"swordsman", 1, Vector2(700, 450), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, 1.0)
	var crits := 0
	var hits := 0
	var mage_crits := 0
	for i in SimWorld.TICK_RATE * 25:
		world.step()
		for event in world.events:
			if event.type != SimEvent.Type.HIT:
				continue
			hits += 1
			var source := world.get_unit(event.source_id)
			if event.critical:
				crits += 1
				if source != null and source.def.has_tag(&"mage"):
					mage_crits += 1
	assert_true(hits > 20, "they fought: %d hits" % hits)
	assert_true(crits > 0, "some blows found a gap")
	assert_true(crits * 3 < hits, "but most did not: %d of %d" % [crits, hits])
	assert_eq(mage_crits, 0, "spells never crit")
	assert_empty(world.validate())


func test_shock_is_capped() -> void:
	var world := SimWorld.new(db, 7, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"militia", 1, Vector2(620, 300), Vector2.LEFT)
	for i in 40:
		CriticalHits.shock(world, squad.members[0])
	assert_eq(squad.shock, db.rules.combat.crit_shock_cap)


func test_units_without_crit_columns_never_crit() -> void:
	var inline := make_db(
		"t_line,swords,1,melee,100,0,40,10,10,blade,0,30,1,300,none,0,0,0,0,4,2,100,50,infantry,\n"
	)
	assert_eq(inline.get_unit(&"t_line").crit_chance, 0)
	assert_eq(inline.get_unit(&"t_line").crit_mult, 1.0)
	for id: StringName in db.units:
		var def := db.get_unit(id)
		assert_true(def.crit_chance >= 0 and def.crit_chance <= 20, "%s: sane chance" % id)
		if def.has_tag(&"mage") or def.has_tag(&"grenade"):
			assert_eq(def.crit_chance, 0, "%s: spells and grenades never crit" % id)
