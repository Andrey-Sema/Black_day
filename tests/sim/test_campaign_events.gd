extends TestCase
## The hard mode's limits and the campaign's battle events (CampaignEvents, SiegeIncidents):
## 13 squads, reinforcements by day, six towers, more enemy gold; traitors at the gate and
## saboteurs in every campaign.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _hard_state() -> CampaignState:
	return CampaignState.start(db, 9, AssaultDirector.Difficulty.OATHBOUND, 0)


func test_hard_means_the_hard_challenge_or_oathbound() -> void:
	var normal := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	assert_false(CampaignEvents.hard(normal))
	assert_eq(normal.squad_cap(), db.rules.economy.squad_cap)
	normal.challenge = 1
	assert_true(CampaignEvents.hard(normal), "the story's Hard challenge")
	var hard := _hard_state()
	assert_true(CampaignEvents.hard(hard), "Oathbound")
	assert_eq(hard.squad_cap(), 13)


func test_hard_reinforcements_arrive_by_day() -> void:
	var state := _hard_state()
	var tier_two := db.get_unit(&"swordsman")
	var tier_three := db.get_unit(&"pikeman")
	var tier_four := db.get_unit(&"halberdier")
	assert_eq(CampaignEvents.tier_lock(state, tier_two), "")
	assert_false(CampaignEvents.tier_lock(state, tier_three).is_empty(), "day 1: no tier 3")
	assert_false(state.hire(db, &"pikeman").is_empty())
	assert_false(CampaignEvents.reinforcement_banner(state).is_empty(), "the banner says so")
	state.day = 2
	assert_eq(CampaignEvents.tier_lock(state, tier_three), "", "day 2: tier 3")
	assert_false(CampaignEvents.tier_lock(state, tier_four).is_empty(), "but not tier 4 yet")
	state.day = 3
	assert_eq(CampaignEvents.tier_lock(state, tier_four), "", "day 3: tier 4 and up")
	assert_eq(CampaignEvents.reinforcement_banner(state), "")
	state.day = 1
	state.days_before = 2  # a later story scene: the act's days count
	assert_eq(CampaignEvents.tier_lock(state, tier_four), "")


func test_hard_allows_six_towers() -> void:
	var state := _hard_state()  # 1695 gold: room for more than six arrow towers
	var built := 0
	var walls: Array = state.fort.get("walls", [])
	for section in walls.size():
		var notice := CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_TOWER, section, &"arrow"
		)
		if notice.is_empty():
			built += 1
	var siege := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	CampaignFort.restore(siege, state.fort)
	assert_eq(siege.towers.size(), 6, "built %d" % built)
	assert_empty(state.audit())


func test_hard_gives_the_enemy_1200_more() -> void:
	var state := _hard_state()
	var replay := CampaignBattle.scenario(state, db)
	var hard := BattleSetup.from_replay(db, replay).commander.budget
	(replay.setup["campaign"] as Dictionary)["hard"] = false
	var plain := BattleSetup.from_replay(db, replay).commander.budget
	assert_eq(hard - plain, 1200)


func test_traitors_break_the_gate_for_the_rest_of_the_campaign() -> void:
	var state := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var incidents := world.siege.incidents
	assert_eq(incidents.traitor_chance(), 110, "1.1 % in the normal mode")
	incidents.fallen = 10
	assert_eq(incidents.traitor_chance(), 160, "+0.05 % for every fallen soldier")
	incidents.fallen = 1000
	assert_eq(incidents.traitor_chance(), 600, "at most 6 %")
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	world.siege.set_gate(world, SiegeCommand.Action.CLOSE_GATE)
	world.siege.phase = SiegeBattle.Phase.ASSAULT
	var period := db.rules.events.traitor_period_ticks
	for roll in 400:
		world.tick = (roll + 1) * period
		incidents.update(world)
		if incidents.gate_broken:
			break
	assert_true(incidents.gate_broken, "6 % a roll: the traitors strike")
	assert_true(gate.leaves_open and gate.grate_raised, "the gate stands open")
	world.siege.set_gate(world, SiegeCommand.Action.CLOSE_GATE)
	assert_true(gate.leaves_open, "and cannot be shut")
	CampaignBattle._carry_incidents(state, incidents)
	assert_true(state.gate_broken, "the next battle too")
	assert_eq(state.traitor_bonus, 600, "the fallen weigh on the next roll, capped")
	state.phase = CampaignState.Phase.NIGHT
	var gold := state.gold
	assert_eq(CampaignEvents.repair_gate(state), "")
	assert_false(state.gate_broken)
	assert_eq(gold - state.gold, 600, "600 gold to mend it")
	assert_true(state.advance())
	assert_eq(state.traitor_bonus, 300, "half forgiven each morning")
	assert_empty(state.audit())


func test_saboteurs_blow_up_or_idle_towers_the_castle_and_buildings() -> void:
	var state := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 2, &"arrow"), "")
	assert_eq(state.build(db, "market"), "")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var incidents := siege.incidents
	assert_eq(incidents.buildings, PackedStringArray(["market"]))
	var tower: SiegeTower = siege.towers.values()[0]
	var full := tower.hp
	for i in 60:
		incidents._sabotage(world)
	var struck := tower.hp < full or tower.ready_at == SiegeIncidents.SILENT
	assert_true(struck, "the tower was blown up or put out of action")
	assert_true(siege.keep.hp < siege.keep.max_hp, "the castle took a blast")
	assert_eq(incidents.sabotaged, PackedStringArray(["market"]))
	CampaignBattle._carry_incidents(state, incidents)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_false(state.working("market"), "no market income the next day")
	state.day += 1
	assert_true(state.working("market"), "back the day after")
