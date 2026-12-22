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
	assert_eq(hard.squad_cap(), db.rules.events.hard_squad_cap)


## 0.19.0: the reinforcements no longer bar tier 3 and up (the buildings each tier needs do
## that); they bring free squads instead (test_reinforcements.gd).
func test_hard_mode_no_longer_bars_the_higher_tiers() -> void:
	var state := _hard_state()
	var tier_three := db.get_unit(&"pikeman")
	var tier_four := db.get_unit(&"halberdier")
	assert_eq(CampaignEvents.hire_lock(state, tier_three), "Tier 3 squads need barracks.")
	assert_eq(CampaignEvents.hire_lock(state, tier_four), "Tier 4 squads need a School of War.")
	assert_false(CampaignEvents.reinforcement_banner(state).is_empty(), "the banner says so")
	state.day = db.rules.events.upper_tier_day
	assert_eq(CampaignEvents.reinforcement_banner(state), "")


func test_hard_allows_eight_towers() -> void:
	var state := _hard_state()
	state.earn("assault", 3000)  # room for more than eight arrow towers (230 gold each)
	CampaignSupplyFixture.stock(db, state, 3)
	CampaignSupplyFixture.stock(db, state, 3)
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
	assert_eq(siege.towers.size(), db.rules.events.hard_tower_limit, "built %d" % built)
	assert_eq(db.rules.events.hard_tower_limit, 8)
	assert_empty(state.audit())


func test_hard_gives_the_enemy_2040_more() -> void:
	var state := _hard_state()
	var replay := CampaignBattle.scenario(state, db)
	var hard := BattleSetup.from_replay(db, replay).commander.budget
	(replay.setup["campaign"] as Dictionary)["hard"] = false
	var plain := BattleSetup.from_replay(db, replay).commander.budget
	assert_eq(hard - plain, 2040)


func test_traitors_break_the_gate_for_the_rest_of_the_campaign() -> void:
	var state := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var incidents := world.siege.incidents
	assert_eq(incidents.traitor_chance(), 77, "0.77 % in the normal mode")
	incidents.fallen = 10
	assert_eq(
		incidents.traitor_chance(), 112, "relative reduction also applies to casualty pressure"
	)
	incidents.fallen = 1000
	assert_eq(incidents.traitor_chance(), 420, "the final capped chance is cut once")
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	world.siege.set_gate(world, SiegeCommand.Action.CLOSE_GATE)
	world.siege.phase = SiegeBattle.Phase.ASSAULT
	var period := db.rules.events.traitor_period_ticks
	for roll in 400:
		world.tick = (roll + 1) * period
		incidents.update(world)
		if incidents.gate_broken:
			break
	assert_true(incidents.gate_broken, "4.2 % a roll: the traitors strike")
	assert_true(gate.leaves_open and gate.grate_raised, "the gate stands open")
	world.siege.set_gate(world, SiegeCommand.Action.CLOSE_GATE)
	assert_true(gate.leaves_open, "and cannot be shut")
	CampaignBattle._carry_incidents(state, incidents)
	assert_true(state.gate_broken, "the next battle too")
	assert_eq(state.traitor_bonus, 600, "the fallen weigh on the next roll, capped")
	state.phase = CampaignState.Phase.NIGHT
	CampaignSupplyFixture.commission(db, state)
	var gold := state.gold
	assert_eq(CampaignEvents.repair_gate(state), "")
	assert_false(state.gate_broken)
	assert_eq(gold - state.gold, 450, "450 gold to mend it")
	assert_true(state.advance())
	assert_eq(state.traitor_bonus, 300, "half forgiven each morning")
	assert_empty(state.audit())


## A playtest: a sabotaged catapult stood with its arm up for the rest of the battle and never
## fired again, which read as a frozen tower. Now it is silent for saboteur_silence_seconds.
func test_a_sabotaged_tower_fires_again_after_the_silence() -> void:
	var field := BattleSetup.FIELD
	var world := SimWorld.new(db, 41, field)
	var siege := SiegeBattle.new(db.siege, field)
	world.siege = siege
	var section := siege.fortress.segments[2]
	var site := roundi(section.center())
	siege.build_tower(section.index, &"arrow", site)
	var tower: SiegeTower = siege.towers[site]
	world.spawn_squad(&"militia", 1, tower.point(siege.fortress) + Vector2(200, 0), Vector2.LEFT)
	var silence := db.rules.events.saboteur_silence_ticks
	assert_true(silence > 0 and silence < SimWorld.TICK_RATE * 120, "a pause, not the battle")
	tower.sabotaged_until = world.tick + silence
	tower.ready_at = tower.sabotaged_until
	var shots_before := siege.shots.size()
	for i in silence - 1:
		SiegeWarfare.update(world, siege)
		world.tick += 1
	assert_eq(tower.ready_at, tower.sabotaged_until, "silent while the saboteurs' damage lasts")
	assert_true(siege.shots.size() <= shots_before)
	for i in 2:
		SiegeWarfare.update(world, siege)
		world.tick += 1
	assert_true(tower.ready_at > tower.sabotaged_until, "the tower shoots again")


func test_saboteurs_blow_up_or_idle_towers_the_castle_and_buildings() -> void:
	var state := CampaignState.start(db, 9, AssaultDirector.Difficulty.VETERAN, 0)
	CampaignSupplyFixture.stock(db, state)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, 2, &"arrow"), "")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var siege := world.siege
	var incidents := siege.incidents
	assert_eq(incidents.buildings, PackedStringArray(["market"]))
	var tower: SiegeTower = siege.towers.values()[0]
	var full := tower.hp
	for i in 60:
		incidents._sabotage(world)
	var silenced := tower.sabotaged_until > 0
	assert_true(tower.hp < full or silenced, "the tower was blown up or put out of action")
	if silenced:
		var silence := db.rules.events.saboteur_silence_ticks
		assert_eq(tower.sabotaged_until, world.tick + silence)
		assert_eq(tower.ready_at, tower.sabotaged_until, "silent for a while, not the battle")
	assert_true(siege.keep.hp < siege.keep.max_hp, "the castle took a blast")
	assert_eq(incidents.sabotaged, PackedStringArray(["market"]))
	CampaignBattle._carry_incidents(state, incidents)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_false(state.working("market"), "no market income the next day")
	state.day += 1
	assert_true(state.working("market"), "back the day after")
