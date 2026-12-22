extends TestCase

const ACT := SiegeCommand.Action
var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _state() -> CampaignState:
	var state := CampaignState.start(db, 62, 1, 0)
	state.earn("assault", 4500)
	return state


func _hire_workers(state: CampaignState, count: int) -> void:
	assert_eq(state.build(db, "house"), "")
	assert_eq(state.build(db, "smithy"), "")
	for index in count:
		assert_eq(CampaignSmithy.crew(state, 1), "")


func test_production_needs_the_market_and_gold_needs_two_workers() -> void:
	var state := _state()
	assert_eq(state.metal, 0)
	_hire_workers(state, 1)
	assert_eq(TownLife.population(state), 6)
	assert_eq(CampaignSmithy.metal_at_dawn(state), 0)
	assert_eq(state.stock("metal"), "A working market is required.")
	assert_eq(state.build(db, "market"), "")
	assert_eq(CampaignSmithy.metal_at_dawn(state), 5)
	assert_eq(CampaignSmithy.income(state), 0)
	assert_eq(CampaignSmithy.crew(state, 1), "")
	assert_eq(CampaignSmithy.metal_at_dawn(state), 8)
	assert_eq(CampaignSmithy.income_range(state), Vector2i(75, 120))
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(CampaignSmithy.metal_at_dawn(state), 10)
	var forecast := CampaignSmithy.income(state, state.day + 1)
	assert_true(forecast in range(103, 149))
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(state.metal, 10)
	assert_eq(CampaignSmithy.income(state), forecast)
	assert_true(state.summary.contains("Smithy sales: +%d gold" % forecast))
	assert_empty(state.audit())
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(restored != null)
	assert_eq(restored.smithy_crew, 2)
	assert_eq(restored.metal, 10)
	assert_eq(restored.building_count("smithy"), 2)


func test_armor_kits_take_one_metal_each_and_do_not_make_it_from_nothing() -> void:
	var state := _state()
	assert_eq(state.build(db, "market"), "")
	var before := state.gold
	assert_eq(state.stock("metal"), "")
	assert_eq(state.metal, 3)
	assert_eq(state.gold, before - 51)
	assert_eq(state.build(db, "armory"), "")
	assert_eq(state.kits, 0)
	assert_eq(state.metal, 3)
	_hire_workers(state, 1)
	TownLife.morning(state)
	assert_eq(state.kits, 3)
	assert_eq(state.metal, 5)
	state.kits = 5
	TownLife.forge(state)
	assert_eq(state.kits, 6)
	assert_eq(state.metal, 4)
	state.idle_buildings["market"] = state.day
	state.kits = 0
	TownLife.forge(state)
	assert_eq(state.kits, 0)
	assert_eq(state.metal, 4)


func test_market_bought_metal_covers_simple_tower_but_not_heavy_or_invalid_work() -> void:
	var state := _state()
	assert_eq(state.build(db, "market"), "")
	var before := state.gold
	var section := 0
	assert_true(
		CampaignFort.change(state, db, ACT.BUILD_TOWER, section, &"arrow").contains("metal")
	)
	assert_eq(state.gold, before)
	assert_eq(state.stock("metal"), "")
	for kind: StringName in [&"cannon", &"bombard", &"mortar", &"catapult"]:
		assert_eq(
			WorkPermit.refusal(state, db, null, ACT.BUILD_TOWER, kind), CampaignSmithy.HEAVY_LOCK
		)
	assert_eq(
		CampaignFort.change(state, db, ACT.BUILD_TOWER, section, &"cannon"),
		CampaignSmithy.HEAVY_LOCK
	)
	assert_eq(state.metal, 3)
	assert_false(CampaignFort.change(state, db, ACT.BUILD_TOWER, -1, &"arrow").is_empty())
	assert_eq(state.metal, 3)
	assert_eq(CampaignFort.change(state, db, ACT.BUILD_TOWER, section, &"arrow"), "")
	assert_eq(state.metal, 2)
	assert_false(CampaignFort.change(state, db, ACT.BUILD_TOWER, section, &"arrow").is_empty())
	assert_eq(state.metal, 2, "failed placement never consumes material")


func test_gates_have_the_same_requirement_in_battle_and_prep() -> void:
	var state := _state()
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var gate := world.siege.fortress.segments[world.siege.fortress.gate_index]
	gate.hp = 1
	world.siege.repair_wall(world, gate, 100)
	assert_eq(gate.hp, 1)
	CampaignFort.store(state, world.siege)
	state.gate_broken = true
	var before := state.gold
	assert_eq(CampaignEvents.repair_gate(state), CampaignSmithy.GATE_LOCK)
	assert_eq(CampaignFort.change(state, db, ACT.REPAIR, gate.index, &""), CampaignSmithy.GATE_LOCK)
	assert_eq(state.gold, before)
	assert_eq(state.build(db, "market"), "")
	_hire_workers(state, 1)
	assert_eq(CampaignEvents.repair_gate(state), "")
	assert_eq(CampaignFort.change(state, db, ACT.REPAIR, gate.index, &""), "")
	var revised := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var repaired := revised.siege.fortress.segment(gate.index)
	assert_true(repaired.hp > 1)
	revised.siege.repair_wall(revised, repaired, 100)
	assert_true(repaired.hp > 1 + CampaignFort.repair_amount(state))
