extends TestCase


func test_current_foot_ranks_and_mounted_soldiers_have_ordered_march_paces() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(9, false)
	replay.setup["left"] = {}
	replay.setup["right"] = {}
	var world := BattleSetup.from_replay(db, replay)
	var paces: Array[float] = []
	for id: StringName in [&"militia", &"swordsman", &"rondashier", &"greatsword", &"swordmaster"]:
		paces.append(world.spawn_squad(id, 0, Vector2(500, 400), Vector2.RIGHT, 1).def.speed)
	var wanted: Array[float] = [15.75, 14.175, 12.6, 11.655, 10.71]
	for i in wanted.size():
		assert_near(paces[i], wanted[i], 0.001)
	for line: Array in [
		[&"slinger", &"archer", &"crossbowman", &"arquebusier", &"musketeer"],
		[&"scout_rider", &"dragoon", &"reiter", &"winged_hussar", &"gendarme"],
		[&"harpy", &"wyvern", &"dragon"],
	]:
		var last := INF
		for id: StringName in line:
			var pace := SideStats.def_for(world, db.get_unit(id), 0).speed
			assert_true(pace < last, str(id))
			last = pace
	for def: UnitDef in db.units.values():
		assert_true(def.march_speed > 0.0, str(def.id))


func test_player_bonus_applies_to_spawns_but_does_not_leak_into_the_enemy() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(9, false)
	replay.setup["left"] = {"musketeer": 1}
	replay.setup["right"] = {"musketeer": 1}
	var world := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	var ally := world.squads[0]
	var enemy := world.squads[1]
	var raw := db.get_unit(&"musketeer")
	assert_eq(ally.members[0].hp, roundi(raw.max_hp * 1.15))
	assert_eq(ally.def.damage, roundi(raw.damage * 1.07) + 1)
	assert_eq(ally.def.melee_damage, roundi(raw.melee_damage * 1.07) + 1)
	assert_eq(ally.drill.guard_percent, 7)
	var prior_hp := roundi(raw.max_hp * db.rules.combat.enemy_health_percent / 100.0)
	assert_eq(enemy.def.max_hp, roundi(prior_hp * 1.05))
	assert_true(enemy.drill == null)
	assert_eq(raw.max_hp, 177)
	var hp := ally.members[0].hp
	Combat.apply_damage(world, ally.members[0], 107, ally.anchor)
	assert_eq(ally.members[0].hp, hp - 100)
	var hired := world.spawn_squad(&"musketeer", 0, Vector2(520, 440), Vector2.RIGHT, 1)
	assert_eq(hired.def, ally.def)
	assert_eq(hired.drill.guard_percent, 7)


func test_general_and_bonuses_follow_player_control_even_on_the_attacking_side() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := AssaultPractice.replay(23)
	var world := BattleSetup.from_replay(db, replay)
	assert_true(world.attacker_controlled)
	for squad in world.squads:
		if squad.team == 1:
			assert_eq(squad.drill.guard_percent, 7)
		else:
			assert_true(squad.drill == null)
	var general := world.spawn_squad(&"captain", 1, Vector2(650, 320), Vector2.LEFT)
	assert_eq(general.def.speed, 45.5)
	assert_eq(general.def.radius, 16.0)
	assert_true(general.def.has_tag(&"cavalry"))
	assert_true(general.def.has_tag(&"hero"))
	assert_eq(
		general.members[0].max_hp,
		roundi((db.get_unit(&"captain").max_hp + SideStats.GENERAL_HEALTH) * 1.15)
	)
	var opposition := world.spawn_squad(&"captain", 0, Vector2(320, 320), Vector2.RIGHT)
	assert_false(opposition.def.has_tag(&"cavalry"))


func test_recordings_without_balance_version_keep_their_original_units() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(9, false)
	replay.setup.erase(SideStats.ARMY_BALANCE)
	replay.setup.erase(SideStats.TUNING_V2)
	replay.setup["left"] = {"captain": 1}
	var world := BattleSetup.from_replay(db, replay)
	var captain := world.squads[0]
	assert_false(world.army_balance)
	assert_false(captain.def.has_tag(&"cavalry"))
	assert_eq(captain.def.max_hp, 924)
	assert_eq(captain.def.speed, 16.74)
	assert_true(captain.drill == null)
