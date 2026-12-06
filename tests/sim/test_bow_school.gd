extends TestCase

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _state() -> CampaignState:
	var state := CampaignState.start(_db, 707, 1, 0)
	assert_eq(state.build(_db, "school"), "")
	assert_eq(state.build(_db, "barracks"), "")
	for index in 7:
		state.reinforce(_db.get_unit(&"archer"))
	return state


func test_school_upgrades_are_ordered_paid_once_and_signed() -> void:
	var state := _state()
	var gold := state.gold
	var price := state.hire_price(_db.get_unit(&"archer"), false)
	assert_false(BowSchool.upgrade(state, 2).is_empty())
	assert_eq(state.gold, gold)
	assert_eq(BowSchool.upgrade(state, 1), "")
	assert_false(BowSchool.upgrade(state, 1).is_empty())
	assert_eq(state.gold, gold - 250)
	assert_eq(BowSchool.upgrade(state, 2), "")
	assert_eq(state.hire_price(_db.get_unit(&"archer"), false), price * 90 / 100)
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(restored != null)
	if restored != null:
		assert_eq(restored.bow_school_stage, 2)
		assert_empty(restored.audit())


func test_school_research_applies_to_all_ranged_but_trains_only_two_or_five() -> void:
	var state := _state()
	var base := _db.get_unit(&"archer")
	var scenario := CampaignBattle.scenario(state, _db)
	var config: Dictionary = scenario.setup["campaign"]
	var ids: Array = config[BowSchool.TRAINED]
	assert_eq(ids.size(), 2)
	for stage in BowSchool.STAGES:
		assert_eq(BowSchool.upgrade(state, stage + 1), "")
	scenario = CampaignBattle.scenario(state, _db)
	config = scenario.setup["campaign"]
	ids = config[BowSchool.TRAINED]
	assert_eq(ids.size(), 5)
	var first := BattleSetup.from_replay(_db, scenario)
	var second := BattleSetup.from_replay(_db, Replay.from_json(scenario.to_json()))
	var archers := 0
	var drilled := 0
	for row in state.roster:
		assert_false(row.has(Settlement.DRILL), "previews never write back to the live roster")
		var roster_id := DataConvert.to_int(row["id"])
		var squad := first.get_squad(first.supplies.deployment[roster_id])
		if not BowSchool.shooter(squad.def):
			continue
		drilled += int(squad.drill.aim_percent > 0)
		if str(row["kind"]) != "archer":
			continue
		archers += 1
		assert_eq(squad.attack_range(), base.attack_range + 35.0)
		assert_eq(squad.members[0].max_hp, roundi(base.max_hp * 1.15) + 50)
		assert_eq(squad.drill.engine_percent, 15)
		assert_eq(squad.drill.school_crit, 6)
		assert_eq(squad.drill.shot_percent, 6)
	assert_true(archers > drilled)
	assert_eq(drilled, 5)
	for tick in 45:
		first.step()
		second.step()
	assert_eq(first.checksum(), second.checksum())
	assert_empty(first.validate())


func test_powder_conservation_is_deterministic_and_still_requires_a_charge() -> void:
	var state := _state()
	state.powder = 160
	assert_eq(BowSchool.upgrade(state, 1), "")
	var scenario := CampaignBattle.scenario(state, _db)
	var left := BattleSetup.from_replay(_db, scenario)
	var right := BattleSetup.from_replay(_db, scenario)
	var a := left.spawn_squad(&"arquebusier", 0, Vector2(300, 300), Vector2.RIGHT)
	var b := right.spawn_squad(&"arquebusier", 0, Vector2(300, 300), Vector2.RIGHT)
	BattleSupplies.drill_garrison(left, a)
	BattleSupplies.drill_garrison(right, b)
	var charges := 0
	var cost := _db.rules.economy.powder_per_shot
	for attempt in 50:
		var before := left.supplies.powder
		assert_true(BattleSupplies.pay_shot(left, a.members[0]))
		assert_true(BattleSupplies.pay_shot(right, b.members[0]))
		assert_eq(left.supplies.powder, right.supplies.powder)
		charges += int(left.supplies.powder == before - cost)
	assert_true(charges > 5 and charges < 45)
	left.supplies.powder = 0
	assert_false(BattleSupplies.pay_shot(left, a.members[0]))
	assert_eq(left.supplies.powder, 0)


func test_bounty_is_credited_only_to_a_killing_shot_even_after_shooter_death() -> void:
	var state := _state()
	for stage in 3:
		assert_eq(BowSchool.upgrade(state, stage + 1), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var source := world.spawn_squad(&"archer", 0, Vector2(300, 300), Vector2.RIGHT)
	BattleSupplies.drill_garrison(world, source)
	var enemy := world.spawn_squad(&"militia", 1, Vector2(392, 300), Vector2.LEFT, 1)
	var victim := enemy.members[0]
	victim.hp = 1
	var shot := SimProjectile.new()
	var archer := source.members[0]
	shot.setup(0, archer, victim.pos, 0, 10)
	shot.school_kill_gold = source.drill.kill_gold
	archer.hp = 0
	var query: Array[SimUnit] = []
	Combat._impact(world, shot, query)
	assert_eq(world.supplies.shooter_gold, 2)
	Combat._impact(world, shot, query)
	assert_eq(world.supplies.shooter_gold, 2, "second impact does not pay for an already dead unit")
	var other := world.spawn_squad(&"militia", 1, Vector2(400, 500), Vector2.LEFT, 1)
	Combat.apply_damage(world, other.members[0], 9999, Vector2.ZERO)
	assert_eq(world.supplies.shooter_gold, 2, "walls, towers and events do not pay the school")
	shot.reset()
	assert_eq(shot.school_kill_gold, 0, "the projectile pool must not leak bounty")


func test_engine_damage_scales_only_shooters_and_the_school_can_go_idle() -> void:
	var state := _state()
	for stage in BowSchool.STAGES:
		assert_eq(BowSchool.upgrade(state, stage + 1), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var shooters := world.spawn_squad(&"archer", 0, Vector2(300, 300), Vector2.RIGHT)
	var infantry := world.spawn_squad(&"militia", 0, Vector2(450, 350), Vector2.RIGHT)
	BattleSupplies.drill_garrison(world, shooters)
	BattleSupplies.drill_garrison(world, infantry)
	assert_eq(BowSchool.engine_damage(world, shooters.members[0], 100), 122)
	assert_eq(BowSchool.engine_damage(world, infantry.members[0], 100), 100)
	state.idle_buildings["school"] = state.day
	var idle := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_eq(idle.supplies.bow_school_stage, 0)
	assert_eq(state.bow_school_stage, 4, "temporarily unavailable, not forgotten")


func test_normal_and_engine_fire_follow_the_same_conservation_rule() -> void:
	var state := _state()
	assert_eq(BowSchool.upgrade(state, 1), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var wall := world.siege.fortress
	var from := Vector2(wall.x - 360, wall.segments[wall.gate_index].center())
	var to := from + Vector2(90, 0)
	var shooters := world.spawn_squad(&"arquebusier", 0, from, Vector2.RIGHT, 1)
	var enemy := world.spawn_squad(&"militia", 1, to, Vector2.LEFT, 1)
	var ram := SiegeMachine.new(10000, _db.siege.machines[&"ram"], wall.gate_index, to)
	BattleSupplies.drill_garrison(world, shooters)
	for engine: bool in [false, true]:
		world.supplies.powder = 160
		var spent := 0
		var fired := 0
		for trigger in 50:
			var before := world.supplies.powder
			fired += int(_fire_one(world, shooters, enemy.members[0], ram, engine))
			spent += before - world.supplies.powder
		assert_eq(fired, 50, "all pulls have a charge available")
		assert_true(spent > 5 and spent < 45, "both consume and preserve charges")
		world.supplies.powder = 0
		assert_false(_fire_one(world, shooters, enemy.members[0], ram, engine))
		assert_eq(world.supplies.powder, 0)


func _fire_one(
	world: SimWorld, shooters: SimSquad, foe: SimUnit, ram: SiegeMachine, engine: bool
) -> bool:
	var before := world.projectiles.active.size() + world.siege.shots.size()
	var shooter := shooters.members[0]
	shooter.cooldown_ticks = 0
	if engine:
		SiegeOrders._strike_engine(world, shooters, ram, shooters.attack_range(), true)
	else:
		Combat.fire(world, shooter, foe)
	return world.projectiles.active.size() + world.siege.shots.size() == before + 1


func test_shooters_can_acquire_and_fire_outside_the_unupgraded_range() -> void:
	var world := SimWorld.new(_db, 909, BattleSetup.FIELD)
	var archers := world.spawn_squad(&"archer", 0, Vector2(300, 300), Vector2.RIGHT, 1)
	var distance := archers.def.attack_range + archers.def.radius + 32.0
	var enemy := world.spawn_squad(&"militia", 1, Vector2(300 + distance, 300), Vector2.LEFT, 1)
	var archer := archers.members[0]
	var victim := enemy.members[0]
	var gap := CombatRules.gap_between(archer.pos, archer.def.radius, victim.pos, victim.def.radius)
	assert_true(gap > archers.def.attack_range)
	archers.retarget_phase = 0
	archer.retarget_phase = 0
	SquadAI.update(world, archers)
	var query: Array[SimUnit] = []
	UnitAI.update(world, archer, archers, query, false)
	assert_true(world.projectiles.active.is_empty())
	SquadDrill.ensure(archers).extra_reach = 35
	SquadAI.update(world, archers)
	UnitAI.update(world, archer, archers, query, false)
	assert_eq(archer.target_id, victim.id)
	assert_eq(world.projectiles.active.size(), 1)


func test_workshop_queue_cannot_spend_in_a_restored_checkpoint_or_next_dawn() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = CampaignState.start(_db, 707, 1, 0)
	var state := flow.state
	assert_eq(state.build(_db, "school"), "")
	assert_eq(state.build(_db, "tiltyard"), "")
	assert_eq(state.build(_db, "barracks"), "")
	var initial_gold := state.gold
	flow.retry = CampaignCodec.encode(state)
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	flow.receive("retry", "")
	flow.receive("school_research", "1")
	flow.receive("promote", "3 rondashier")
	assert_true(flow.process(world, null), "the preparation checkpoint is restored")
	assert_eq(flow.state.bow_school_stage, 0)
	assert_eq(flow.state.gold, initial_gold)
	assert_eq(Tiltyard.used(flow.state), 0)
	assert_eq(flow.notice, "Morning preparations restored.")

	flow.state.phase = CampaignState.Phase.NIGHT
	flow.receive("advance", "")
	flow.receive("school_research", "1")
	flow.receive("promote", "3 rondashier")
	assert_true(flow.process(world, null))
	assert_eq(flow.state.phase, CampaignState.Phase.MORNING)
	assert_eq(flow.state.day, 2)
	assert_eq(flow.state.bow_school_stage, 0)
	assert_eq(Tiltyard.used(flow.state), 0)
	assert_eq(flow.state.roster[2]["kind"], "swordsman")


func test_workshop_queue_rejects_malformed_or_repeated_research_without_double_charge() -> void:
	var flow := CampaignFlow.new()
	flow.db = _db
	flow.state = CampaignState.start(_db, 707, 1, 0)
	assert_eq(flow.state.build(_db, "school"), "")
	var initial_gold := flow.state.gold
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(flow.state, _db))
	flow.receive("school_research", "1cancel")
	assert_false(flow.process(world, null))
	assert_eq(flow.state.bow_school_stage, 0)
	assert_eq(flow.state.gold, initial_gold)
	flow.receive("school_research", "1")
	flow.receive("school_research", "1")
	assert_true(flow.process(world, null))
	assert_eq(flow.state.bow_school_stage, 1)
	assert_eq(flow.state.gold, initial_gold - 250)


func test_hold_fire_engine_order_gets_stage_four_bonus_without_spending_powder() -> void:
	var state := _state()
	var base := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	for stage in BowSchool.STAGES:
		assert_eq(BowSchool.upgrade(state, stage + 1), "")
	var upgraded := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var base_hit := _hold_fire_engine_hit(base)
	var upgraded_hit := _hold_fire_engine_hit(upgraded)
	assert_true(base_hit > 0)
	assert_eq(upgraded_hit, roundi(base_hit * 1.15))


func _hold_fire_engine_hit(world: SimWorld) -> int:
	var wall := world.siege.fortress
	var pos := Vector2(wall.x - 360, wall.segments[wall.gate_index].center())
	var squad := world.spawn_squad(&"arquebusier", 0, pos, Vector2.RIGHT, 1)
	BattleSupplies.drill_garrison(world, squad)
	squad.fire_mode = SimSquad.FireMode.HOLD_FIRE
	var ram := SiegeMachine.new(10000, _db.siege.machines[&"ram"], wall.gate_index, pos)
	world.siege.machines.append(ram)
	world.supplies.powder = 0
	SiegeOrders._hit_engine(world, squad, ram)
	assert_eq(world.supplies.powder, 0)
	assert_true(world.siege.shots.is_empty())
	return ram.max_hp - ram.hp


func test_an_empty_gunpowder_volley_does_not_shock_the_enemy() -> void:
	var state := _state()
	assert_eq(BowSchool.upgrade(state, 1), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var wall := world.siege.fortress
	var from := Vector2(wall.x - 360, wall.segments[wall.gate_index].center())
	var to := from + Vector2(160, 0)
	var shooters := world.spawn_squad(&"arquebusier", 0, from, Vector2.RIGHT, 2)
	var enemy := world.spawn_squad(&"militia", 1, to, Vector2.LEFT, 1)
	BattleSupplies.drill_garrison(world, shooters)
	shooters.fire_mode = SimSquad.FireMode.VOLLEY
	shooters.target_squad_id = enemy.id
	world.supplies.powder = 0
	UnitAI.fire_volley(world, shooters)
	assert_true(world.projectiles.active.is_empty())
	assert_eq(enemy.shock, 0, "a volley that never fired cannot cause panic")
	world.supplies.powder = 160
	for unit in shooters.members:
		unit.cooldown_ticks = 0
	UnitAI.fire_volley(world, shooters)
	assert_eq(world.projectiles.active.size(), 2)
	assert_eq(enemy.shock, _db.rules.combat.volley_shock)
