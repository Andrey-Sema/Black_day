extends TestCase
## Current combat data, three real battle setups, and replay/ledger boundaries.

const RESERVE_NOTICE := "Crown Reserve! %d squads reinforce the enemy. Their target: %s"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_soldier_modifiers_apply_once_to_the_correct_side_and_characteristic() -> void:
	var replay := AssaultPractice.replay(33)
	var previous := Replay.from_json(replay.to_json())
	previous.setup.erase(SideStats.TUNING_V2)
	var current := BattleSetup.from_replay(db, replay)
	var legacy := BattleSetup.from_replay(db, previous)
	assert_true(current.attacker_controlled and current.siege_tuning)
	for kind: StringName in [&"pikeman", &"archer", &"captain", &"gendarme", &"dragoon", &"wyvern"]:
		var def := db.get_unit(kind)
		var ally := SideStats.def_for(current, def, 1)
		var prior_ally := SideStats.def_for(legacy, def, 1)
		var enemy := SideStats.def_for(current, def, 0)
		var prior_enemy := SideStats.def_for(legacy, def, 0)
		if def.has_tag(&"cavalry"):
			_assert_cavalry(def, ally, enemy)
		else:
			assert_eq(ally.damage, prior_ally.damage + 1, str(kind))
			assert_eq(ally.melee_damage, prior_ally.melee_damage + int(prior_ally.melee_damage > 0))
			assert_eq(ally.max_hp, prior_ally.max_hp)
			assert_eq(ally.armor, prior_ally.armor)
		var expected := 1.05 if kind in [&"pikeman", &"archer", &"dragoon"] else 1.0
		assert_near(ally.speed, prior_ally.speed * expected)
		assert_near(enemy.speed, prior_enemy.speed * 0.85)
		assert_eq(enemy.max_hp, roundi(prior_enemy.max_hp * 1.05))
		assert_eq(enemy.damage, prior_enemy.damage)
		assert_eq(ally, SideStats.def_for(current, def, 1), "cached, not applied twice")
	assert_eq(SideStats.engine_pace(current), SideStats.engine_pace(legacy))
	assert_eq(SideStats.slow_clock(current, 200), SideStats.slow_clock(legacy, 200))


## The player's horse: +30% health and armor, +20% damage; the enemy's horse has none of it.
func _assert_cavalry(def: UnitDef, ally: UnitDef, enemy: UnitDef) -> void:
	assert_near(ally.max_hp, def.max_hp * 1.15 * 1.3, 4.0, str(def.id))
	assert_eq(ally.armor, roundi(def.armor * 1.3))
	assert_near(ally.damage, def.damage * 1.07 * 1.2 + 1.0, 1.0)
	assert_eq(enemy.armor, roundi(def.armor * db.rules.combat.enemy_armor_percent / 100.0))


func test_campaign_salvage_and_rent_keep_paying_past_previous_battle_caps() -> void:
	var state := CampaignState.start(db, 501, 0, 0)
	var economy := state.economy
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.build(db, "tenement"), "")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var kinds := db.get_unit(&"militia")
	for i in 780:
		world.supplies.record_kill(kinds)
	var raw := roundi(world.supplies.kills * economy.loot_per_kill) * 106 / 100
	assert_true(raw > economy.assault_salvage_cap)
	assert_eq(world.supplies.salvage(state, false, db.story), raw)
	var rent := 780 * economy.tenement_kill_gold
	assert_eq(CampaignBattle.rent(state, 780), rent)
	world.siege.winner = 0
	var gold := state.gold
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.gold - gold, (economy.assault_reward + raw) * 180 / 100 + 780 + rent + 875)
	assert_empty(state.audit())


func test_story_defense_and_raid_have_no_salvage_ceiling() -> void:
	var state := CampaignState.start(db, 505, 0, 0)
	state.story_id = db.story.start
	var economy := state.economy
	var supplies := BattleSupplies.new({}, economy, true)
	supplies.kills = 700
	supplies.bounty = 900
	var raw := roundi(supplies.kills * economy.loot_per_kill) + supplies.bounty
	var proceeds := raw * economy.story_salvage_percent * 106 / 10000
	assert_true(proceeds > economy.story_assault_salvage_cap)
	assert_true(proceeds > economy.story_raid_salvage_cap)
	assert_eq(supplies.salvage(state, false, db.story), proceeds)
	assert_eq(supplies.salvage(state, true, db.story), proceeds)
	assert_eq(supplies.kill_bonus(), 700)


func test_endless_spoils_can_exceed_old_allowance_but_not_treasury() -> void:
	var world := BattleSetup.from_replay(db, BattleSetup.endless_replay(503, 0, 0))
	var camp := world.commander.camp
	var old_cap := world.commander.rules.endless_spoils_cap
	var gold := camp.gold
	assert_eq(camp.earn_spoils(old_cap + 8), old_cap + 8)
	var kind := db.get_unit(&"militia")
	camp.record_kill(kind)
	assert_eq(camp.gold - gold, old_cap + 8 + roundi(db.rules.economy.loot_per_kill) + 1)
	camp.earn_spoils(camp.economy.gold_limit)
	assert_eq(camp.gold, camp.economy.gold_limit)
	assert_eq(camp.earn_spoils(1), 0, "a full treasury, not a round cap")


func test_paid_campaign_and_endless_repairs_use_discount_but_gate_does_not() -> void:
	var state := CampaignState.start(db, 507, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress.segments[0]
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	wall.damage(40)
	gate.damage(40)
	assert_eq(CampaignTowerRepair.price(state), 24)
	assert_eq(CampaignTowerRepair.section_price(state, world.siege, gate), 52)
	var before := state.gold
	assert_eq(CampaignTowerRepair.mend_paid_section(state, world.siege, wall), "")
	assert_eq(state.gold, before - 17)
	assert_eq(wall.hp, wall.max_hp)
	assert_empty(state.audit())
	var endless := BattleSetup.from_replay(db, BattleSetup.endless_replay(510, 0, 0))
	var camp := endless.commander.camp
	var section := endless.siege.fortress.segments[0]
	var tower := SiegeTower.new(0, db.siege.towers[&"arrow"], roundi(section.center()))
	camp.stage = EndlessCamp.Stage.TRUCE
	camp.gold = 24
	tower.hp -= 40
	assert_true(EndlessCommand.repair_tower(endless, tower, camp))
	assert_eq(camp.gold, 0)
	assert_eq(tower.hp, tower.max_hp(endless.siege.catalog))


func test_crown_reserve_replaces_the_necromancers_only_in_current_assaults() -> void:
	var replay := BattleSetup.commander_replay(513, 0, 0)
	var current := BattleSetup.from_replay(db, replay)
	replay.setup.erase(SideStats.TUNING_V2)
	var legacy := BattleSetup.from_replay(db, replay)
	current.step()
	legacy.step()
	current.commander.main_section = 2
	var rules := db.rules.stratagems
	for world: SimWorld in [current, legacy]:
		world.tick = rules.necronomicon_period_ticks
		while EnemyNecronomicon.roll(world) >= rules.necronomicon_chance:
			world.tick += rules.necronomicon_period_ticks
	var before := current.squads.size()
	var spent := current.commander.spent
	current.commander.raid = true
	EnemyNecronomicon.update(current, current.commander)
	assert_eq(current.squads.size(), before, "never on a night raid")
	current.commander.raid = false
	EnemyNecronomicon.update(current, current.commander)
	assert_eq(current.squads.size() - before, 3)
	var kinds: Dictionary[StringName, int] = {}
	for index in range(before, current.squads.size()):
		var squad := current.squads[index]
		assert_eq(squad.assault_lane, 2)
		kinds[squad.def.id] = kinds.get(squad.def.id, 0) + 1
	assert_eq(kinds.get(&"pikeman", 0), 2)
	assert_eq(kinds.get(&"archer", 0), 1)
	assert_eq(current.commander.spent, spent)
	var latest: Array = current.siege.notices.back()
	assert_eq(latest[0], RESERVE_NOTICE)
	var language := TranslationServer.get_locale()
	TranslationServer.set_locale("ru")
	assert_true(UiText.format_notice(latest).begins_with("Резерв Короны"))
	TranslationServer.set_locale(language)
	var old_count := legacy.squads.size()
	EnemyNecronomicon.update(legacy, legacy.commander)
	assert_eq(legacy.squads.size() - old_count, 5)
	assert_true(legacy.siege.warning_log[-1].begins_with("Necronomicon!"))


func test_story_attack_settlement_pays_its_opposing_side_kills_once() -> void:
	var state := CampaignState.start(db, 511, 0, 0)
	state.story_id = "ridge_pass"
	StoryAssault.bind_state(state, db)
	StoryAssault.fund(state, db)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.siege_tuning and world.attacker_controlled)
	var defender := world.allied_squads(0)[0].members[0]
	Combat.apply_damage(world, defender, defender.hp + 50, defender.pos)
	assert_eq(world.supplies.kills, 1)
	var gold := state.gold
	world.siege.winner = 1
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.gold, gold + 1 + 875)
	assert_false(CampaignBattle.settle(state, world))
	assert_eq(state.gold, gold + 1 + 875)
	assert_empty(state.audit())


func test_slow_decoy_commits_before_next_wave_without_migrating_other_squads() -> void:
	var current := BattleSetup.commander_replay(516, 1, 0)
	var recorded := Replay.from_json(current.to_json())
	recorded.setup.erase(SideStats.TUNING_V2)
	for setup: Replay in [current, recorded]:
		var world := BattleSetup.from_replay(db, setup)
		var director := world.commander
		var ruse := director.ruses
		var wall := world.siege.fortress
		var position := wall.face(wall.segments[2], 1, 1000.0)
		var decoy := director.free_squad(world, &"pikeman", 2, position)
		var other := director.free_squad(world, &"archer", 2, position + Vector2(0, 110))
		director.waves = 1
		director.next_wave = 20
		ruse.kind = AssaultRuses.Kind.WHEEL
		ruse.origin = 2
		ruse.target = 3
		ruse.turned = false
		ruse.squads.append(decoy.id)
		world.tick = 18
		ruse.update(world, director)
		assert_false(ruse.turned, "still marching on the decoy")
		world.tick = 19
		ruse.update(world, director)
		assert_eq(director.next_wave, 20, "unchanged schedule")
		assert_eq(ruse.turned, world.siege_tuning)
		assert_eq(decoy.assault_lane, 3 if world.siege_tuning else 2)
		assert_eq(other.assault_lane, 2, "no unrelated squad is retargeted")
