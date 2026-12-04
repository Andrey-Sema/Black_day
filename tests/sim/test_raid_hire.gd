extends TestCase
## Night raid reinforcements (RaidHireCommand, ReinforcePanel): up to economy.raid_hires
## squads hired during the raid, within the gold the raid began with, paid and enlisted when
## it is over.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_night_raid_hires_two_squads_and_pays_for_them_after() -> void:
	var state := CampaignState.start(db, 56, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true), "the night raid")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.supplies.raid_room, db.rules.economy.raid_hires)
	var price := state.hire_price(db.get_unit(&"militia"))
	var squads := _defenders(world)
	var too_dear := RaidHireCommand.create(world.tick + 1, &"militia", state.gold + 1)
	assert_false(world.queue_command(too_dear), "more than the raid's gold")
	for i in 2:
		assert_true(world.queue_command(RaidHireCommand.create(world.tick + 1, &"militia", price)))
		world.step()
	assert_eq(_defenders(world), squads + 2, "two squads muster behind the gate")
	var hired := world.get_squad(world.supplies.raid_squads[1])
	assert_eq(hired.team, 0)
	assert_true(hired.anchor.x < world.siege.fortress.x, "inside the walls")
	var third := RaidHireCommand.create(world.tick + 1, &"militia", price)
	assert_false(world.queue_command(third), "two squads a night")
	var copy := RaidHireCommand.from_dict(third.to_dict())
	assert_eq([copy.profile, copy.price, copy.tick], [third.profile, third.price, third.tick])
	var gold := state.gold
	var roster := state.roster.size()
	CampaignBattle._enlist_raid_hires(state, world)
	assert_eq(state.gold, gold - 2 * price, "paid after the raid")
	assert_eq(state.roster.size(), roster + 2, "and kept in the army")
	assert_empty(state.audit())


func test_raid_rejects_a_forged_price_and_morning_hiring_restrictions() -> void:
	var state := _night_state()
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var price := state.hire_price(db.get_unit(&"militia"))
	assert_false(world.queue_command(RaidHireCommand.create(world.tick + 1, &"militia", 0)))
	assert_false(world.queue_command(RaidHireCommand.create(world.tick + 1, &"militia", price - 1)))
	var locked := &"greatsword"
	var locked_price := state.hire_price(db.get_unit(locked))
	assert_false(CampaignEvents.hire_lock(state, db.get_unit(locked)).is_empty())
	assert_false(world.queue_command(RaidHireCommand.create(world.tick + 1, locked, locked_price)))
	state.trials = CampaignState.Trial.ARCHERS_ONLY
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_false(world.queue_command(RaidHireCommand.create(world.tick + 1, &"militia", price)))


func test_raid_cannot_reuse_an_armory_kit_and_pays_the_quoted_charges() -> void:
	var state := _night_state()
	var def := db.get_unit(&"militia")
	var regular := state.hire_price(def)
	state.buildings["armory"] = true
	state.kits = 1
	var discount := state.hire_price(def)
	assert_true(discount < regular)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	# Both orders are issued before the sim has used the only kit.
	for i in 2:
		var quote := RaidHireCommand.create(1, def.id, discount)
		assert_true(world.queue_command(quote))
		replay.record(quote)
	world.step()
	assert_eq(world.supplies.raid_squads.size(), 1)
	var second := RaidHireCommand.create(2, def.id, regular)
	assert_true(world.queue_command(second))
	replay.record(second)
	world.step()
	assert_eq(world.supplies.raid_prices, PackedInt32Array([discount, regular]))
	var witness := BattleWitness.new(db, Replay.from_json(replay.to_json()), world)
	witness.start(false)
	assert_eq(witness.verdict, BattleWitness.Verdict.HONEST)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_false(CampaignBattle.settle(state, world), "never settle or charge twice")
	var fees: Array[int] = []
	for entry in state.ledger.entries:
		if entry["reason"] == "hire":
			fees.append(DataConvert.to_int(entry["amount"]))
	assert_eq(fees, [-discount, -regular])
	assert_eq(state.kits, 0)
	assert_empty(state.audit())


func test_reinforcement_panel_requotes_after_the_last_kit() -> void:
	var state := _night_state()
	var def := db.get_unit(&"militia")
	var regular := state.hire_price(def)
	state.buildings["armory"] = true
	state.kits = 1
	var discount := state.hire_price(def)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var panel := ReinforcePanel.new()
	panel.requested.connect(
		func(kind: StringName, price: int) -> void:
			assert_true(world.queue_command(RaidHireCommand.create(world.tick + 1, kind, price)))
	)
	panel.refresh(world, state)
	var button_label := UiText.unit(def.id)
	var button: Button
	for node in panel.find_children("*", "Button", true, false):
		var candidate := node as Button
		if candidate.text.begins_with(button_label + " ·"):
			button = candidate
			break
	assert_true(button != null)
	if button != null:
		assert_false(button.disabled)
		assert_eq(button.text, "%s · %d g" % [button_label, discount])
		button.pressed.emit()
		world.step()
		panel.refresh(world, state)
		assert_eq(button.text, "%s · %d g" % [button_label, regular])
		button.pressed.emit()
		world.step()
		assert_eq(world.supplies.raid_prices, PackedInt32Array([discount, regular]))
	panel.free()


func test_raid_reinforcements_do_not_muster_on_top_of_another_formation() -> void:
	var state := _night_state()
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var def := db.get_unit(&"militia")
	var desired := RaidHireCommand.muster_point(world)
	var blocker := world.spawn_squad(def.id, 0, desired, Vector2.RIGHT)
	var hire := RaidHireCommand.create(1, def.id, state.hire_price(def))
	assert_eq(hire.validate(world), "")
	hire.apply(world)
	assert_eq(world.supplies.raid_squads.size(), 1)
	if not world.supplies.raid_squads.is_empty():
		var placed := world.get_squad(world.supplies.raid_squads[0])
		for member in placed.members:
			for other in blocker.members:
				assert_true(member.pos.distance_to(other.pos) >= 2.0 * def.radius)


func _night_state() -> CampaignState:
	var state := CampaignState.start(db, 56, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	return state


func test_day_assaults_take_no_raid_hires() -> void:
	var state := CampaignState.start(db, 57, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.supplies.raid_room, 0)
	var hire := RaidHireCommand.create(world.tick + 1, &"militia", 10)
	assert_false(world.queue_command(hire), "requires a night raid")


func test_raid_room_stops_at_the_keep_cap() -> void:
	var state := CampaignState.start(db, 58, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	while state.roster.size() < state.squad_cap() - 1:
		state.reinforce(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.raid_room(state), 1, "one place left")
	state.reinforce(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.raid_room(state), 0)


static func _defenders(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(squad.team == 0)
	return count
