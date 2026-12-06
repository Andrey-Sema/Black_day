extends TestCase
## Integration coverage for the economy, relief, construction, traps and next-day AI.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _campaign() -> CampaignState:
	return CampaignState.start(db, 19, AssaultDirector.Difficulty.VETERAN, 0)


func _battle(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_hard_flags_and_compound_budget() -> void:
	var state := _campaign()
	state.challenge = 1
	var first := _battle(state).commander
	assert_eq(first.oaths, AssaultDirector.HARD_OATHS)
	state.day = 2
	var second := _battle(state).commander
	assert_eq(second.budget, roundi(first.budget * 1.07))
	state.day = 3
	assert_eq(_battle(state).commander.budget, roundi(second.budget * 1.07))
	state.day = 1
	assert_eq(_battle(state).commander.budget, first.budget)
	assert_eq(state.economy.gold_limit, 30000)
	var normal := AssaultDirector.new(db.rules.director, 1, AssaultDirector.Oath.NIGHT_RAIDS, false)
	assert_eq(normal.oaths, AssaultDirector.Oath.NIGHT_RAIDS)


func test_kings_relief_counts_squads_returns_fugitives_and_stops_at_the_line() -> void:
	var world := _battle(_campaign())
	var incidents := world.siege.incidents
	var survivors := world.squads[0]
	survivors.routed = true
	survivors.members[0].withdrawing = true
	var victims := world.squads.slice(1, 5)
	for squad: SimSquad in victims:
		for member in squad.members:
			Combat.apply_damage(world, member, 10000, member.pos)
	assert_eq(incidents.lost_squads, 4)
	assert_eq(incidents.king_chance(), 230)
	assert_eq(incidents.king_at, SimWorld.TICK_RATE * 10)
	incidents.lost_squads += 1
	assert_eq(incidents.king_chance(), 270)
	incidents.lost_squads = 30
	assert_eq(incidents.king_chance(), 500)
	incidents.rules.king_chance = 10000
	incidents.rules.king_chance_cap = 10000
	world.tick = incidents.king_at - 1
	incidents.update(world)
	assert_false(incidents.king_arrived)
	world.tick += 1
	incidents.update(world)
	assert_true(incidents.king_arrived)
	assert_false(survivors.routed)
	assert_false(survivors.members[0].withdrawing)
	var relief: Array[SimSquad] = []
	for squad in world.squads:
		if squad.king_destination.is_finite():
			relief.append(squad)
	assert_eq(relief.size(), 3)
	if relief.size() != 3:
		return
	assert_eq(relief[0].def.id, &"guard_pike")
	assert_eq(relief[1].def.id, &"guard_pike")
	assert_eq(relief[2].def.id, &"winged_hussar")
	var rider := relief[2]
	assert_near(rider.march_speed, 1.3)
	rider.anchor.x = world.siege.keep.line_x
	SquadAI.update(world, rider)
	assert_near(rider.march_speed, 1.0)
	assert_false(rider.king_destination.is_finite())


func test_lucky_find_applies_to_tier_three_and_is_credited_once() -> void:
	var state := _campaign()
	assert_eq(db.rules.events.find_chance, 600)
	db.rules.events.find_chance = 10000
	assert_true(CampaignBattle.begin(state, false))
	var world := _battle(state)
	var militia := world.spawn_squad(&"militia", 1, Vector2(1200, 700), Vector2.LEFT, 1)
	var pike := world.spawn_squad(&"pikeman", 1, Vector2(1200, 800), Vector2.LEFT, 1)
	Combat.apply_damage(world, militia.members[0], 10000, Vector2.ZERO)
	assert_eq(world.supplies.found_gold, 0)
	Combat.apply_damage(world, pike.members[0], 10000, Vector2.ZERO)
	var found := world.supplies.found_gold
	assert_true(found >= 80 and found <= 175)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_true(state.gold >= state.economy.start_gold + found)
	assert_false(CampaignBattle.settle(state, world))
	assert_empty(state.audit())


func test_lucky_find_has_a_cooldown_even_when_tier_three_kills_bunch_up() -> void:
	var state := _campaign()
	db.rules.events.find_chance = 10000
	assert_true(CampaignBattle.begin(state, false))
	var world := _battle(state)
	var incidents := world.siege.incidents
	var def := db.get_unit(&"pikeman")
	incidents.lucky_find(world, def)
	var first := world.supplies.found_gold
	assert_true(first >= db.rules.events.find_gold_min)
	for i in 30:
		incidents.lucky_find(world, def)
	assert_eq(world.supplies.found_gold, first)
	world.tick = SiegeIncidents.FIND_COOLDOWN - 1
	incidents.lucky_find(world, def)
	assert_eq(world.supplies.found_gold, first)
	world.tick += 1
	incidents.lucky_find(world, def)
	assert_true(world.supplies.found_gold >= first + db.rules.events.find_gold_min)


func test_masons_spend_in_wall_tower_building_order_at_dawn() -> void:
	var state := _campaign()
	var point := Vector2(690.0, 810.0)
	assert_eq(state.build(db, "market", point), "")
	CampaignSupplyFixture.stock(db, state)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 1, &"arrow"), "")
	var world := _battle(state)
	var wall := world.siege.fortress.segments[0]
	wall.hp = 100
	var tower: SiegeTower = world.siege.towers.values()[0]
	tower.hp = 1
	var market := world.siege.works.buildings[0]
	market.hp = 1
	state.fort = CampaignFort.snapshot(world.siege)
	state.masons_due = true
	state.phase = CampaignState.Phase.NIGHT
	var before := state.gold
	assert_true(state.advance())
	var next := _battle(state)
	var repaired_tower: SiegeTower = next.siege.towers.values()[0]
	assert_eq(next.siege.fortress.segments[0].hp, wall.max_hp)
	assert_eq(repaired_tower.hp, 1 + tower.max_hp(db.siege) * 30 / 100 * 2)
	assert_eq(next.siege.works.buildings[0].hp, 1)
	assert_true(state.gold >= before)
	assert_true(state.summary.contains("182"))
	assert_false(state.masons_due)


func test_placed_building_takes_damage_and_is_removed_from_campaign() -> void:
	var state := _campaign()
	var point := Vector2(740.0, 800.0)
	assert_eq(state.build(db, "market", point), "")
	assert_false(state.build(db, "smithy", point).is_empty(), "the plot is occupied")
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(saved != null)
	if saved == null:
		return
	assert_true(CampaignBattle.begin(saved, false))
	var world := _battle(saved)
	var building := world.siege.works.buildings[0]
	assert_eq(building.point, point)
	assert_eq(building.hp, 160)
	var raiders := world.spawn_squad(&"swordsman", 1, point, Vector2.LEFT)
	for hit in 20:
		var attacker := raiders.members[0]
		attacker.cooldown_ticks = 0
		WallAssault.strike(world, attacker, raiders)
		if building.hp == 0:
			break
	assert_eq(building.hp, 0)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(saved, world))
	assert_false(saved.working("market"))
	assert_empty(saved.fort.get("buildings", []) as Array)


func test_sapper_counters_each_trap_without_a_slow() -> void:
	for kind: StringName in db.siege.traps:
		var world := _battle(_campaign())
		var section := world.siege.fortress.gate_index
		world.tick = 1
		world.siege.build_trap(section, kind)
		var trap: SiegeTrap = world.siege.traps[section]
		var sapper := world.spawn_squad(&"sapper", 1, trap.position, Vector2.LEFT, 1).members[0]
		SiegeHazards.update(world, world.siege)
		assert_eq(trap.profile.hp - trap.hp, roundi(sapper.def.damage * 2.5), str(kind))
		assert_eq(sapper.slow_until, 0)
		assert_eq(sapper.hp, sapper.def.max_hp)
		for hit in 20:
			sapper.cooldown_ticks = 0
			SiegeHazards.update(world, world.siege)
			if trap.spent:
				break
		assert_true(trap.spent, str(kind))


func test_next_day_ai_keeps_a_bounded_observation_across_save() -> void:
	var state := _campaign()
	assert_true(CampaignBattle.begin(state, false))
	var world := _battle(state)
	var breached := 0
	world.siege.fortress.segments[breached].hp = 0
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_true(state.advance())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	if restored == null:
		return
	var intel := _battle(restored).commander.intel
	assert_true(intel != null)
	if intel != null:
		assert_eq(intel.lane_weight(breached), AssaultIntel.MAX_BREACH_WEIGHT)


func test_previous_signed_starting_balances_still_load() -> void:
	var state := _campaign()
	for previous in [895, 1695] as Array[int]:
		var root: Dictionary = JSON.parse_string(CampaignCodec.encode(state))
		var data: Dictionary = root["state"]
		data["gold"] = float(previous)
		data["ledger"] = [[1.0, "start", float(previous)]]
		root["version"] = 6
		root["signature"] = Seal.signature_of(JSON.stringify(data))
		var restored := CampaignCodec.decode(JSON.stringify(root), db)
		assert_true(restored != null)
		if restored != null:
			assert_eq(restored.gold, previous)
			assert_true(restored.verified)
			assert_empty(restored.audit())


func test_hard_oaths_are_locked_in_the_commander_menu() -> void:
	var menu := CommanderMenu.new()
	tree.root.add_child(menu)
	menu._select_difficulty(AssaultDirector.Difficulty.OATHBOUND)
	for flag in menu._oath_buttons:
		var button := menu._oath_buttons[flag]
		var forced := (flag & AssaultDirector.HARD_OATHS) != 0
		assert_eq(button.disabled, forced)
		assert_eq(button.button_pressed, forced)
	menu._select_difficulty(AssaultDirector.Difficulty.VETERAN)
	assert_false(menu._oath_buttons[AssaultDirector.Oath.DREAD].button_pressed)
	menu.free()


func test_gate_strength_and_paid_repair() -> void:
	var state := _campaign()
	var world := _battle(state)
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	assert_eq(gate.max_hp, 1190)
	gate.hp -= 100
	state.fort = CampaignFort.snapshot(world.siege)
	CampaignSupplyFixture.commission(db, state)
	var before := state.gold
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, gate.index, &""), "")
	assert_eq(before - state.gold, state.economy.repair_cost * 2)
	var restored := _battle(state).siege.fortress
	assert_eq(restored.segments[gate.index].hp, gate.max_hp)


func test_rebuilt_powder_store_can_be_destroyed_outside_the_wall() -> void:
	var state := _campaign()
	state.fort["warehouse"] = 0
	state.buildings.erase("warehouse")
	var at := Vector2(1450.0, 800.0)
	assert_eq(state.build(db, "warehouse", at), "")
	var world := _battle(state)
	assert_eq(world.siege.powder_position, at)
	var attackers := world.spawn_squad(&"swordsman", 1, at, Vector2.LEFT)
	for hit in 20:
		var soldier := attackers.members[0]
		soldier.cooldown_ticks = 0
		WallAssault.strike(world, soldier, attackers)
		if world.siege.powder_hp == 0:
			break
	assert_eq(world.siege.powder_hp, 0)
	assert_true(world.supplies.warehouse_lost)
