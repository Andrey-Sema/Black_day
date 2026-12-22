extends TestCase
## Forced odds make these fixed-tick edge cases independent of luck.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _state(rank: int = 2) -> CampaignState:
	var state := CampaignState.start(db, 511, 0, AssaultDirector.Oath.NIGHT_RAIDS)
	state.buildings["castle"] = rank
	return state


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_rank_two_events_are_opt_in_for_new_replays() -> void:
	var state := _state(1)
	assert_true(_world(state).siege.castle_events == null)
	state.buildings["castle"] = 2
	var replay := CampaignBattle.scenario(state, db)
	assert_true(BattleSetup.from_replay(db, replay).siege.castle_events != null)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase(CastleEventRecord.KEY)
	assert_true(BattleSetup.from_replay(db, replay).siege.castle_events == null)


func test_corruption_pays_once_and_survives_night_checkpoint() -> void:
	db.rules.events.corruption_chance = 10000
	db.rules.events.vassal_chance = 0
	var state := _state()
	state.phase = CampaignState.Phase.ASSAULT
	var world := _world(state)
	var events := world.siege.castle_events
	var before := state.gold
	var period := db.rules.events.corruption_period_ticks
	world.tick = period - 1
	events.step(world)
	assert_eq(events.corruption_gold, 0)
	world.tick = period
	events.step(world)
	var amount := events.corruption_gold
	assert_true(amount >= 1030 and amount <= 2220)
	assert_eq(UiText.campaign_gold(state, world, true), before + amount)
	world.tick = 2 * period
	events.step(world)
	assert_eq(events.corruption_gold, amount)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.castle_event_record.gold_day, state.day)
	assert_empty(state.audit())
	assert_true(not CampaignBattle.settle(state, world), "the reward cannot settle twice")
	state.phase = CampaignState.Phase.MORNING
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	loaded.phase = CampaignState.Phase.RAID
	var night := _world(loaded)
	night.tick = period
	night.siege.castle_events.step(night)
	assert_eq(night.siege.castle_events.corruption_gold, 0)


func test_vassal_reserves_two_slots_and_travels_without_combat() -> void:
	db.rules.events.corruption_chance = 0
	db.rules.events.vassal_chance = 10000
	var state := _state()
	var period := db.rules.events.vassal_period_ticks
	while state.roster.size() < state.squad_cap() - 1:
		state.reinforce(db.get_unit(&"swordsman"))
	var full := _world(state)
	full.tick = period
	full.siege.castle_events.step(full)
	assert_eq(full.siege.castle_events.record.cavalry_day, 0, "one slot is not enough")
	state.roster.pop_back()
	var world := _world(state)
	var events := world.siege.castle_events
	world.tick = period - 1
	events.step(world)
	assert_true(not events.convoy_point(world, 0).is_finite())
	world.tick = period
	events.step(world)
	var gate := CampaignDeployment.north_postern(world.siege.fortress)
	assert_true(events.convoy_point(world, 0).x < gate.x)
	assert_true(events.cavalry_ids.is_empty(), "an approaching convoy has no combat bodies")
	var passed_gate := false
	for tick in range(period + 1, period + 800):
		world.tick = tick
		events.step(world)
		passed_gate = passed_gate or events.postern_open(world)
	assert_true(passed_gate)
	assert_eq(events.cavalry_ids.size(), 2)
	assert_true(not events.convoy_point(world, 0).is_finite())
	assert_eq(events.record.cavalry_day, state.day)
	for id in events.cavalry_ids:
		var squad := world.get_squad(id)
		assert_true(squad != null and squad.def.tier == 2 and squad.team == 0)
		assert_true(world.siege.fortress.courtyard_bounds().has_point(squad.anchor))
	state.phase = CampaignState.Phase.ASSAULT
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.roster.size(), state.squad_cap())


func test_guard_ignores_sold_walls_and_cannot_break_or_retrigger() -> void:
	db.rules.events.vassal_chance = 0
	db.rules.events.corruption_chance = 0
	var state := _state()
	var world := _world(state)
	var events := world.siege.castle_events
	var line := world.siege.fortress.segments
	line[0].dismantled = true
	line[0].hp = 0
	var broken := 0
	for section in line:
		if not section.gate and not section.dismantled:
			section.hp = 0
			broken += 1
			if broken == 2:
				break
	world.tick = 5
	events.step(world)
	assert_true(not events.record.guard_used)
	for section in line:
		if not section.gate and section.hp > 0:
			section.hp = 0
			break
	world.tick = 10
	events.step(world)
	assert_true(events.record.guard_used)
	var guards := 0
	for squad in world.squads:
		if not squad.morale_immune:
			continue
		guards += 1
		assert_true(squad.def.tier in [2, 4])
		assert_eq(squad.order, SimSquad.Order.ATTACK_MOVE)
		squad.members[0].hp = 1
		squad.shock = 10000
		world.morale.assess(world, squad)
		assert_true(not squad.routed and not squad.members[0].withdrawing)
		assert_true(
			world.queue_command(MoveCommand.create(11, PackedInt32Array([squad.id]), squad.anchor))
		)
	assert_eq(guards, 2)
	var count := world.squads.size()
	events.step(world)
	assert_eq(world.squads.size(), count)
	state.castle_event_record = events.record
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null and loaded.castle_event_record.guard_used)


func test_guard_counts_seven_distinct_new_tower_hits_not_starting_damage() -> void:
	db.rules.events.vassal_chance = 0
	db.rules.events.corruption_chance = 0
	var state := _state()
	var world := _world(state)
	var siege := world.siege
	for site in range(112, 1400, 128):
		world.siege.build_tower(world.siege.fortress.section_at(site).index, &"arrow", site)
	var towers: Array[SiegeTower] = []
	towers.assign(siege.towers.values())
	assert_true(towers.size() >= 7)
	towers[6].hp -= 20  # pre-existing damage must not count
	var events := CastleSiegeEvents.new(CastleEventRecord.new(), 1, 0, siege)
	for index in 6:
		towers[index].hp -= 1
	world.tick = 5
	events.step(world)
	assert_true(not events.record.guard_used)
	towers[0].hp -= 1
	events.step(world)
	assert_true(not events.record.guard_used, "one tower can count only once")
	towers[6].hp -= 1
	world.tick = 10
	events.step(world)
	assert_true(events.record.guard_used)


func test_in_battle_save_reconstructs_both_pending_events() -> void:
	db.rules.events.vassal_chance = 10000
	db.rules.events.corruption_chance = 10000
	var state := _state()
	state.phase = CampaignState.Phase.ASSAULT
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	for step in db.rules.events.vassal_period_ticks + 15:
		world.step()
	var events := world.siege.castle_events
	assert_true(events.convoy_point(world, 0).is_finite() and events.cavalry_ids.is_empty())
	assert_true(events.corruption_gold > 0)
	var path := "user://castle-ii-events-save.json"
	assert_eq(BattleSave.write(world, replay, 0, CampaignCodec.encode(state), "", path), OK)
	var save := BattleSave.read(path)
	assert_true(save != null)
	var restored := BattleSetup.from_replay(db, save.replay)
	assert_true(save.fast_forward(restored))
	BattleSave.remove(path)
	assert_eq(restored.siege.castle_events.corruption_gold, events.corruption_gold)
	assert_eq(restored.siege.castle_events.convoy_point(restored, 0), events.convoy_point(world, 0))
