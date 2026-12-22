extends TestCase
## Real battle endings; short deadlines and a struck keep are injected only to skip idle ticks.

const PHASE := CampaignState.Phase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _profile() -> StoryProfile:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	profile.prepare(db, StoryOpening.RIDGE)
	return profile


func _battle(state: CampaignState, plan: int = -1) -> SimWorld:
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	if plan >= 0:
		var config: Dictionary = replay.setup["campaign"]
		config["fortress_director_v1"] = plan
	return BattleSetup.from_replay(db, replay)


func test_dusk_is_not_defeat_until_fifth_day_and_never_earns_victory() -> void:
	var story := _profile()
	for day in range(1, 6):
		var state := story.battle
		assert_eq(state.day, day)
		assert_eq(state.phase, PHASE.MORNING)
		var world := _battle(state)
		world.siege.assault_end = 1
		world.step()
		assert_eq(world.get_winner(), 0)
		assert_true(CampaignBattle.settle(state, world))
		assert_false(CampaignBattle.settle(state, world))
		assert_empty(state.audit())
		assert_false(story.record_victory(db))
		if day == 5:
			assert_eq(state.phase, PHASE.DEFEAT)
			assert_eq(state.summary, ExpeditionFront.LAST)
			break
		assert_eq(state.phase, PHASE.MORNING)
		assert_eq(state.day, day + 1)
		var copy := StoryCodec.decode(StoryCodec.encode(story), db)
		assert_true(copy != null, "dawn %d is loadable" % (day + 1))
		if copy == null:
			return
		story = copy


func test_early_victory_is_immediate_even_on_last_tick_and_loads() -> void:
	var story := _profile()
	var state := story.battle
	var world := _battle(state)
	world.siege.assault_end = 1
	world.siege.keep.damage(world, world.siege.keep.hp)
	world.step()
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.phase, PHASE.VICTORY)
	assert_eq(state.day, 1)
	assert_true(story.record_victory(db))
	assert_false(story.record_victory(db))
	assert_true(StoryCodec.decode(StoryCodec.encode(story), db) != null)
	assert_empty(state.audit())


func test_enemy_fort_losses_field_works_and_roster_survive_dawn_without_refunds() -> void:
	var story := _profile()
	var state := story.battle
	var home := JSON.stringify(state.fort)
	var world := _battle(state, 0)
	var gate := world.siege.fortress.gates[0]
	world.siege.damage_wall(world, gate, gate.hp)
	world.siege.keep.damage(world, 310)
	var lost := world.allied_squads(1)[0]
	var count := state.fit_count()
	for unit in lost.members:
		Combat.apply_damage(world, unit, unit.hp * 100, unit.pos)
	var at := StoryFieldCamp.zone(world).end - Vector2.ONE * 100.0
	assert_true(world.queue_command(AssaultPlayerCommand.build_camp(1, &"workshop", at)))
	world.siege.assault_end = 2
	world.step()
	var camp := world.assault_player.field_camp
	assert_true(camp.entries.has(&"workshop"))
	if not camp.entries.has(&"workshop"):
		return
	camp.entries[&"workshop"].hp -= 40
	world.step()
	assert_true(CampaignBattle.settle(state, world))
	assert_true(state.fit_count() < count)
	assert_eq(JSON.stringify(state.fort), home)
	assert_true(state.expedition_works.is_empty())
	var copy := StoryCodec.decode(StoryCodec.encode(story), db)
	assert_true(copy != null)
	if copy == null:
		return
	var tomorrow := BattleSetup.from_replay(db, CampaignBattle.scenario(copy.battle, db))
	assert_eq(tomorrow.siege.keep.max_hp - tomorrow.siege.keep.hp, 310)
	assert_eq(tomorrow.siege.fortress.gates[0].hp, db.rules.economy.repair_amount)
	assert_eq(
		tomorrow.assault_player.field_camp.entries[&"workshop"].hp, db.rules.camp.building_hp - 40
	)
	assert_false(ExpeditionPlan.refund(copy.battle, tomorrow, &"workshop").is_empty())
	assert_eq(copy.battle.gold, tomorrow.assault_player.starting_gold)
	assert_empty(tomorrow.validate())


func test_all_plans_debit_their_purse_and_distinct_setups_replay() -> void:
	var seen := {}
	for plan in ExpeditionDirector.COUNT:
		var story := _profile()
		var world := _battle(story.battle, plan)
		var director := world.assault_player.director
		assert_eq(director.policy, plan)
		assert_true(director.purse >= 0)
		var total := director.purse
		for label: String in ["fortress", "army", "towers", "traps"]:
			assert_true(director.spent.has(label), "%d %s" % [plan, label])
		for cost: int in director.spent.values():
			total += cost
		assert_eq(total * db.rules.economy.expedition_gold_percent / 100, story.battle.gold)
		assert_eq(director.patrols.size(), db.rules.director.expedition_sortie[plan])
		var setup := JSON.stringify(CampaignFort.snapshot(world.siege))
		assert_false(seen.has(setup), "unique placement %d" % plan)
		seen[setup] = true
		assert_empty(world.validate())


func test_expedition_mirrors_both_neighbor_columns_not_the_old_act_markup() -> void:
	var state := _profile().battle
	var defense := CampaignState.start(db, 17, 0, 0)
	defense.story_id = StoryOpening.SALT
	defense.duration = DataConvert.to_int(db.story.nodes[defense.story_id]["days"])
	defense.fort["west_field"] = true
	for day in range(1, 6):
		state.day = day
		defense.day = day
		StoryAssault.fund(state, db)
		var stats: Dictionary = CampaignBattle.scenario(defense, db).setup["campaign"]
		assert_eq(
			state.gold,
			(
				(
					DataConvert.to_int(stats["story_budget"])
					+ DataConvert.to_int(stats["west_budget"])
				)
				* db.rules.economy.expedition_gold_percent
				/ 100
			)
		)
		assert_empty(state.audit())


func test_riders_reach_the_clicked_wall_and_stop_after_the_breach() -> void:
	var state := _profile().battle
	var world := _battle(state, 0)
	var wall := world.siege.fortress
	var piece := wall.segments[2]
	var from := wall.face(piece, 1, 140.0)
	var riders := world.spawn_squad(&"scout_rider", 1, from, Vector2.LEFT)
	var ids := PackedInt32Array([riders.id])
	var selection := Selection.new(1)
	selection.select_ids(ids)
	var gesture := OrderGesture.new()
	var top := BattleSpace.project(wall.center(piece), wall.height)
	gesture.press(wall.center(piece), top)
	var click := gesture.release(world, selection, BattleOrders.new(), top, top, false, 1.0)
	assert_true(click is MoveCommand, "right click on the visible battlement")
	if not click is MoveCommand:
		return
	assert_eq((click as MoveCommand).point, wall.center(piece))
	assert_true(world.queue_command(click))
	var before := piece.hp
	for tick in 100:
		world.step()
		if piece.hp < before:
			break
	assert_true(riders.anchor.x < from.x)
	assert_true(piece.hp < before, "mounted order deals real damage")
	assert_true(before - piece.hp < 20, "a charge is not a battering ram")
	world.siege.damage_wall(world, piece, piece.hp)
	world.step()
	assert_eq(riders.order, SimSquad.Order.NONE)
	assert_empty(world.validate())


func test_legacy_replay_does_not_buy_a_director_or_change_riders() -> void:
	var state := _profile().battle
	var replay := CampaignBattle.scenario(state, db)
	var config: Dictionary = replay.setup["campaign"]
	config.erase("fortress_director_v1")
	var world := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_true(world.assault_player.director == null)
	assert_eq(world.siege.towers.size(), 3)
	assert_empty(world.validate())


func test_every_assault_stage_has_a_neighbor_and_keeps_its_own_castle() -> void:
	var openings := {}
	for id in db.story.order:
		if not db.story.is_assault(id):
			continue
		var row := db.story.nodes[id]
		var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 0, 0)
		state.story_id = id
		state.duration = DataConvert.to_int(row["days"])
		state.challenge = 1
		StoryAssault.bind_state(state, db)
		StoryAssault.fund(state, db)
		assert_eq(state.duration, 5, id)
		var neighbor := 0
		for other in db.story.order:
			if not db.story.is_assault(other) and db.story.stages[id] == db.story.stages[other]:
				neighbor += 1
		assert_eq(neighbor, 1, id)
		var world := _battle(state)
		var director := world.assault_player.director
		openings[director.policy] = DataConvert.to_int(openings.get(director.policy)) + 1
		var tower := world.siege.ring_turrets.towers[0]
		tower.hp -= 17
		world.siege.assault_end = 1
		world.step()
		assert_true(CampaignBattle.settle(state, world), id)
		assert_empty(world.validate())
		var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(copy != null, id)
		if copy == null:
			continue
		var tomorrow := _battle(copy)
		assert_eq(tomorrow.siege.ring_turrets.act_id, DataConvert.to_int(row["act"]), id)
		assert_eq(tomorrow.siege.ring_turrets.towers[0].hp, tower.hp, id)
		assert_true(tomorrow.assault_player.director.purse >= 0, id)
		assert_empty(tomorrow.validate())
	var stages := 0
	for id in db.story.order:
		stages += int(db.story.is_assault(id))
	assert_eq(openings.size(), stages, "Act 1 assaults each open differently")
	for policy: int in openings:
		assert_eq(openings[policy], 1, "opening %d" % policy)


func test_every_sortie_destroys_its_priority_work_without_a_player_order() -> void:
	for plan in range(ExpeditionDirector.Plan.RAID, ExpeditionDirector.COUNT):
		var world := _battle(_profile().battle, plan)
		var director := world.assault_player.director
		var camp := world.assault_player.field_camp
		var kind := ExpeditionDirector.TARGETS[plan - ExpeditionDirector.Plan.RAID]
		var at := StoryFieldCamp.zone(world).end - Vector2.ONE * 100.0
		assert_true(world.queue_command(AssaultPlayerCommand.build_camp(1, kind, at)))
		world.step()
		assert_true(camp.entries.has(kind))
		if not camp.entries.has(kind):
			continue
		var building := camp.entries[kind]
		# Isolate the final approach and fighting from the full interception trial in the bot.
		for i in director.patrols.size():
			var squad := world.get_squad(director.patrols[i])
			DefenderGround.land(world, squad, at + Vector2.LEFT.rotated(i * 0.55) * 70.0)
		for tick in 12 * SimWorld.TICK_RATE:
			world.step()
			if not building.active():
				break
		assert_false(building.active(), "plan %d: %s (%d HP)" % [plan, kind, building.hp])
		assert_empty(world.validate())
