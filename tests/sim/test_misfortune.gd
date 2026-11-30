extends TestCase
## Misfortunes and the arcane ward (0.15.0): P_final = P x 0.7 with an arcane tower standing,
## never stacking, only for the defenders' misfortunes; and the small battle effects of the
## keep's buildings.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_an_arcane_tower_wards_once_however_many_stand() -> void:
	var world := _siege()
	var siege := world.siege
	var wall := siege.fortress
	assert_near(Misfortune.ward(world), 1.0)
	siege.build_tower(wall.gate_index + 1, &"arcane")
	assert_near(Misfortune.ward(world), 0.7)
	assert_near(Misfortune.chance(world, Misfortune.Kind.JAM, 0.4), 0.28, 0.0001, "40% -> 28%")
	siege.build_tower(wall.gate_index - 1, &"arcane")
	assert_near(Misfortune.ward(world), 0.7, 0.0001, "two towers: still x0.7, not x0.49")


func test_a_fallen_or_lost_arcane_tower_wards_nothing() -> void:
	var world := _siege()
	var section := world.siege.fortress.segments[world.siege.fortress.gate_index + 1]
	world.siege.build_tower(section.index, &"arcane")
	var tower: SiegeTower = world.siege.towers.values()[0]
	section.captured = true
	assert_near(Misfortune.ward(world), 1.0, 0.0001, "captured section")
	section.captured = false
	tower.hp = 0
	assert_near(Misfortune.ward(world), 1.0, 0.0001, "destroyed")


func test_only_the_defenders_misfortunes_are_warded() -> void:
	var world := _siege()
	world.siege.build_tower(world.siege.fortress.gate_index + 1, &"arcane")
	assert_near(Misfortune.chance(world, Misfortune.Kind.MISFIRE, 0.3, 1), 0.3)
	assert_near(Misfortune.chance(world, Misfortune.Kind.MISFIRE, 0.3, 0), 0.21)


func test_crits_and_hits_do_not_go_through_the_ward() -> void:
	var plain := _siege()
	var warded := _siege()
	warded.siege.build_tower(warded.siege.fortress.gate_index + 1, &"arcane")
	var attacker_a := plain.spawn_squad(&"swordsman", 0, Vector2(900, 300), Vector2.RIGHT)
	var target_a := plain.spawn_squad(&"militia", 1, Vector2(930, 300), Vector2.LEFT)
	var attacker_b := warded.spawn_squad(&"swordsman", 0, Vector2(900, 300), Vector2.RIGHT)
	var target_b := warded.spawn_squad(&"militia", 1, Vector2(930, 300), Vector2.LEFT)
	assert_eq(
		CriticalHits.melee_chance(plain, attacker_a.members[0], target_a.members[0]),
		CriticalHits.melee_chance(warded, attacker_b.members[0], target_b.members[0])
	)


func test_an_ill_omen_comes_about_one_assault_in_five_and_less_with_the_ward() -> void:
	var plain := 0
	var warded := 0
	for seed_value in 600:
		plain += int(_omen(seed_value, false))
		warded += int(_omen(seed_value, true))
	assert_true(plain > 90 and plain < 150, "plain %d of 600 (20%%)" % plain)
	assert_true(warded > 60 and warded < 110, "warded %d of 600 (14%%)" % warded)


func test_a_gun_tower_jams_now_and_then() -> void:
	var world := _siege()
	var jams := 0
	for i in 2000:
		jams += int(Misfortune.strikes(world, Misfortune.Kind.JAM, 0.04))
	assert_true(jams > 50 and jams < 115, "%d jams in 2000 shots (4%%)" % jams)


func test_the_guild_and_the_warehouse_shave_their_misfortunes() -> void:
	var world := _siege()
	world.supplies = BattleSupplies.new(
		{"buildings": ["guild", "warehouse", "market"]}, _db.rules.economy
	)
	assert_eq(world.supplies.buildings, PackedStringArray(["guild", "warehouse"]))
	var omen := Misfortune.chance(world, Misfortune.Kind.OMEN, 0.2)
	assert_near(omen, 0.2 * _db.rules.buildings.guild_omen_factor)
	var spark := Misfortune.chance(world, Misfortune.Kind.SPARK, 0.12)
	assert_near(spark, 0.12 * _db.rules.buildings.warehouse_spark_factor)
	assert_near(Misfortune.chance(world, Misfortune.Kind.JAM, 0.04), 0.04, 0.0001, "others not")


func test_barracks_give_one_more_rally() -> void:
	var world := _siege()
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(700, 300), Vector2.RIGHT)
	squad.routed = true
	squad.rallies = _db.rules.troops.rally_limit
	assert_false(BattleMorale.may_rally(world, squad))
	world.supplies = BattleSupplies.new({"buildings": ["barracks"]}, _db.rules.economy)
	assert_true(BattleMorale.may_rally(world, squad), "the drill yard: one more")


func test_the_infirmary_patches_up_the_wounded_who_fall_back() -> void:
	var world := _siege()
	world.supplies = BattleSupplies.new({"buildings": ["infirmary"]}, _db.rules.economy)
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(700, 300), Vector2.RIGHT)
	var hurt := squad.members[0]
	hurt.hp = 20
	hurt.withdrawing = true
	# Bandaged once a second: long enough to get back to the return share, with a margin.
	var rules := _db.rules.buildings
	var needed := hurt.def.max_hp * rules.infirmary_return_percent / 100 - hurt.hp
	var seconds := ceili(float(needed) / rules.infirmary_heal) + 5
	for i in SimWorld.TICK_RATE * seconds:
		world.tick += 1
		world.morale.move_fugitive(world, hurt, squad)
	assert_true(hurt.hp > 20, "bandaged")
	assert_false(hurt.withdrawing, "back in the line at half health")


func test_campaign_buildings_reach_the_battle() -> void:
	var state := CampaignState.start(_db, 12, 0, 0)
	state.buildings["infirmary"] = true
	var replay := CampaignBattle.scenario(state, _db)
	var world := BattleSetup.from_replay(_db, replay)
	assert_true(Misfortune.has_building(world, "infirmary"))


func _omen(seed_value: int, ward: bool) -> bool:
	var world := SimWorld.new(_db, seed_value, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	if ward:
		world.siege.build_tower(world.siege.fortress.gate_index + 1, &"arcane")
	var squad := world.spawn_squad(&"swordsman", 0, Vector2(700, 300), Vector2.RIGHT)
	world.tick = 1
	Misfortune.update(world)
	return squad.shock > 0


func _siege() -> SimWorld:
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	return world
