extends TestCase
## Enemy durability is a per-battle rule. Legacy dossiers and player expedition kits stay exact.

const PHYSICAL_MODES: Array[StringName] = [&"access", &"ram", &"lob", &"bolt", &"ball"]


func test_new_scripted_siege_only_increases_enemy_hardware() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := BattleSetup.sandbox_replay(7, true)
	var modern := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	for machine in modern.siege.machines:
		var base := machine.profile.hp
		var expected := (base * 125 + 50) / 100 if machine.profile.mode in PHYSICAL_MODES else base
		assert_eq(machine.max_hp, expected, String(machine.profile.id))
		assert_eq(machine.hp, expected)
	assert_empty(modern.validate())
	replay.setup.erase(BattleSetup.TOUGHER_ENGINES)
	var legacy := BattleSetup.from_replay(db, replay)
	for machine in legacy.siege.machines:
		assert_eq(machine.hp, machine.profile.hp)


func test_the_enemy_can_buy_tougher_engines_on_both_fronts() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var east := siege.fortress.gate_index
	var west := siege.fortress.ring.rear_sections()[2]
	world.commander.field_engine(world, &"ram", east, 10000, 130.0)
	WestAssault.deploy_engine(world, world.commander, &"catapult", west)
	assert_eq(siege.machines[siege.machines.size() - 2].hp, 1013)
	assert_eq(siege.machines.back().hp, 450)
	assert_empty(world.validate())


func test_player_ram_and_field_works_remain_base_health() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, AssaultPractice.replay(31))
	for machine in world.siege.machines:
		assert_eq(machine.hp, machine.profile.hp)
	var day := BattleSetup.from_replay(db, BattleSetup.endless_replay(24, 1, 0))
	var gate := day.siege.fortress.gate_index
	var camp := day.siege.add_machine(&"camp_works", gate, Vector2.ZERO)
	assert_eq(camp.hp, camp.profile.hp)
	day.commander.field_engine(day, &"bombard", gate, 10000, 130.0)
	assert_eq(day.siege.machines.back().hp, 475)
