extends TestCase
## A clinic brings members back to existing squads, not whole squads back to life.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _with_swordsmen(count: int) -> CampaignState:
	var state := CampaignState.start(db, 112, 1, 0)
	state.roster.clear()
	for i in count:
		state.reinforce(db.get_unit(&"swordsman"))
	return state


func _squad(world: SimWorld, row: Dictionary) -> SimSquad:
	var id: int = world.supplies.deployment[DataConvert.to_int(row["id"])]
	return world.get_squad(id)


func test_two_levels_cost_200_each_share_one_footprint_and_round_trip() -> void:
	var state := _with_swordsmen(1)
	var start_gold := state.gold
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.gold, start_gold - 200)
	assert_eq(state.build(db, "infirmary"), "")
	assert_eq(state.gold, start_gold - 400)
	assert_eq(state.building_count("infirmary"), 2)
	assert_true(not state.can_build("infirmary"))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db, true)
	assert_true(loaded != null, "signed save with the rescued soldiers reloads")
	if loaded == null:
		return
	assert_eq(loaded.building_count("infirmary"), 2)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	var clinic: SiegeBuilding
	var count := 0
	for building in world.siege.works.buildings:
		if building.kind == "infirmary":
			clinic = building
			count += 1
	assert_eq(count, 1, "a rank upgrade is not a second building")
	if clinic != null:
		assert_eq(CampaignDemolition.work(loaded, db, clinic.point), "")
		assert_eq(loaded.building_count("infirmary"), 0, "no ghost rank after demolition")
		clinic.hp = 0
		CampaignBuildings.carry_damage(state, world.siege)
		assert_eq(state.building_count("infirmary"), 0, "no ghost rank after destruction")


func test_rescue_share_adds_up_across_squads_and_cannot_revive_a_wipe() -> void:
	for rank in [1, 2] as Array[int]:
		var state := _with_swordsmen(3)
		for i in rank:
			assert_eq(state.build(db, "infirmary"), "")
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		var shallow := _squad(world, state.roster[0])
		# Dead bodies may still be in members if the battle ended on the same tick.
		for i in 3:
			shallow.members[i].state = SimUnit.State.DEAD
		var heavy := _squad(world, state.roster[1])
		heavy.members.resize(1)
		var wiped := _squad(world, state.roster[2])
		for member in wiped.members:
			member.state = SimUnit.State.DEAD
		CampaignCasualties.update_after_battle(state, world)
		assert_eq(state.roster.size(), 2)
		assert_eq(state.roster[0]["fit"], 5)
		assert_eq((state.roster[0]["wounded"] as Array).size(), 0 if rank == 1 else 1)
		# 30% (50%) of all ten fallen: the share a small loss leaves over is not dropped.
		assert_eq((state.roster[1]["wounded"] as Array).size(), 3 if rank == 1 else 4)


func test_caps_span_the_battle_and_fugitives_do_not_consume_rescue_places() -> void:
	for rank in [1, 2] as Array[int]:
		var state := _with_swordsmen(13)
		for i in rank:
			assert_eq(state.build(db, "infirmary"), "")
		assert_true(CampaignBattle.begin(state, false))
		var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		for row in state.roster:
			_squad(world, row).members.resize(1)
		var routed := _squad(world, state.roster[0])
		routed.members[0].state = SimUnit.State.FLED
		world.morale.escaped[routed.id] = 1
		world.siege.winner = 0
		assert_true(CampaignBattle.settle(state, world))
		assert_eq(state.roster.size(), 13, "the fled soldier is alive")
		assert_eq(state.roster[0]["fit"], 0)
		assert_eq((state.roster[0]["wounded"] as Array).size(), 3 if rank == 1 else 4)
		var recovered := 0
		for row in state.roster:
			recovered += (row["wounded"] as Array).size()
		assert_eq(recovered, (18 if rank == 1 else 30) + 1)
		assert_true(("Infirmary: %d soldiers due back at dawn" % (recovered - 1)) in state.summary)
		assert_true(state.advance(), "night advances to dawn")
		assert_eq(state.roster[0]["fit"], 3 if rank == 1 else 4)
		var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(loaded != null, "signed dawn save with the recovered soldiers reloads")
		if loaded != null:
			assert_eq(DataConvert.to_int(loaded.roster[0]["fit"]), state.roster[0]["fit"])


func test_disabled_clinic_does_not_rescue_and_existing_wounded_bypass_the_cap() -> void:
	var state := _with_swordsmen(1)
	assert_eq(state.build(db, "infirmary"), "")
	state.idle_buildings["infirmary"] = state.day
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var squad := _squad(world, state.roster[0])
	squad.members.resize(1)
	squad.members[0].hp = 1
	CampaignCasualties.update_after_battle(state, world)
	assert_eq(state.roster.size(), 1, "a wounded soldier still counts as living")
	assert_eq(state.roster[0]["fit"], 0)
	assert_eq(state.roster[0]["wounded"], [state.day + 2])


func test_small_losses_in_many_squads_still_bring_men_back() -> void:
	var state := _with_swordsmen(5)
	assert_eq(state.build(db, "infirmary"), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	for row in state.roster:
		var squad := _squad(world, row)
		for i in 2:
			squad.members[i].state = SimUnit.State.DEAD
	assert_eq(CampaignCasualties.update_after_battle(state, world), 3, "30% of ten fallen")


func test_paid_treatment_returns_soldiers_at_once() -> void:
	var state := _with_swordsmen(1)
	state.reinforce(db.get_unit(&"arquebusier"))
	assert_eq(state.build(db, "infirmary"), "")
	var big: Dictionary = state.roster[0]
	var small: Dictionary = state.roster[1]
	assert_eq(db.get_unit(&"swordsman").squad_size, 8)
	assert_eq(db.get_unit(&"arquebusier").squad_size, 5)
	big["fit"] = 5
	big["wounded"] = [state.day + 1, state.day + 2, state.day + 1]
	small["fit"] = 4
	small["wounded"] = [state.day + 1]
	var one := Clinic.price(state, db.get_unit(&"swordsman"))
	assert_eq(one, ceili(state.hire_price(db.get_unit(&"swordsman"), false) * 0.15))
	var dear := Clinic.price(state, db.get_unit(&"arquebusier"))
	assert_eq(dear, ceili(state.hire_price(db.get_unit(&"arquebusier"), false) * 0.25))
	var before := state.gold
	var id := DataConvert.to_int(big["id"])
	assert_eq(Clinic.treat(state, db, id, 1), "")
	assert_eq(state.gold, before - one)
	assert_eq(big["fit"], 6)
	assert_eq(big["wounded"], [state.day + 1, state.day + 1], "the longest wait goes first")
	assert_eq(Clinic.treat(state, db, id, 3), "This squad has no wounded.")
	assert_eq(Clinic.treat(state, db, id, 2), "")
	assert_eq(big["fit"], 8)
	assert_eq(Clinic.patients(state).size(), 1)
	assert_empty(state.audit())
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, true) != null)
	state.pay("stock", state.gold)
	id = DataConvert.to_int(small["id"])
	assert_eq(Clinic.treat(state, db, id, 1), "You need %d gold for the treatment." % dear)
	state.idle_buildings["infirmary"] = state.day
	assert_eq(Clinic.treat(state, db, id, 1), "A working infirmary is required.")
