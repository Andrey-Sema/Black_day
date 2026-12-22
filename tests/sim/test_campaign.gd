extends TestCase

const PHASE := CampaignState.Phase
const SAVE_TEST: String = "user://test-campaign-checkpoint.json"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_three_days_raid_checkpoint_and_economy_cap() -> void:
	var state := CampaignState.start(db, 87, 0, AssaultDirector.Oath.NIGHT_RAIDS)
	var fort := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var center := fort.segments.size() / 2
	var spacing := fort.lane_stride
	var full := CampaignState.start(db, 87, 0, 0)
	assert_eq(full.squad_cap(), 15, "fifteen squads without barracks")
	while full.roster.size() < full.squad_cap():
		full.reinforce(db.get_unit(&"archer"))
	assert_eq(full.hire(db, &"archer"), "No space for this squad.")
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(state.build(db, "market"), "", "the market feeds the garrison (0.17.0)")
	CampaignSupplyFixture.commission(db, state)
	CampaignSupplyFixture.stock(db, state)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, center, &""), "")
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, center - spacing, &"arrow"),
		""
	)
	# A second bow tower: enemy tiers 3-5 got tougher in 0.16.0 and this test checks the
	# campaign's flow, not its balance.
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, center + spacing, &"arrow"),
		""
	)
	# A third (0.26.0): the castle's corner towers shoot now, and the enemy, who steers clear of
	# the fire it takes, presses the middle of the front harder.
	assert_eq(
		CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_TOWER, center - spacing * 3, &"arrow"
		),
		""
	)
	# 0.21.0: the keep's cannon fires only into its sector; facing straight out it leaves the
	# wall foot towards the gate blind, so the garrison turns it there as a player would.
	for site: String in state.fort["towers"]:
		if str(state.fort["towers"][site]["kind"]) == "cannon":
			for step in 4:
				assert_eq(CampaignTowerAim.turn(state, db, &"left", site.to_int(), Vector2.INF), "")
	# Invest in the actual inner guard and its ramparts rather than the old automatic archers.
	assert_eq(state.build(db, "castle"), "")
	assert_eq(state.build(db, "castle"), "")
	for day in range(1, state.economy.days + 1):
		assert_eq(state.day, day)
		StoryBot.post_unassigned_shooters(db, state)
		_post_general_with_reserve(state, fort)
		assert_true(CampaignBattle.begin(state, false), "day %d begins" % day)
		if not _defend(state):
			return
		if day < state.economy.days:
			# Guns draw from one purse and one powder store; prepare before the raid.
			_resupply_powder(state)
			_repair_frontage(state)
			assert_true(CampaignBattle.raid_due(state), "raid due on day %d" % day)
			assert_true(CampaignBattle.begin(state, true), "raid begins on day %d" % day)
			if not _defend(state):
				return
		state.ransom()
		assert_true(state.advance(), "day %d ends" % day)
		assert_true(
			state.roster.size() <= state.squad_cap(),
			"roster %d of %d" % [state.roster.size(), state.squad_cap()]
		)
		assert_true(state.gold <= state.economy.gold_limit, "gold %d" % state.gold)
		assert_true(state.powder <= state.powder_cap(), "powder %d" % state.powder)
		assert_eq(CampaignFile.save(state, SAVE_TEST), OK)
		var loaded := CampaignFile.load_checkpoint(db, SAVE_TEST)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_TEST))
		if loaded == null:
			fail("failed to reload day %d" % day)
			return
		assert_eq(CampaignCodec.encode(loaded), CampaignCodec.encode(state))
		state = loaded
		if state.can_manage():
			_repair_frontage(state)
			CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, center, &"cannon")
			_resupply_powder(state)
			# Fill the ranks again, as a player would: bigger armies (0.17.0) wear the
			# garrison down faster than the starting army can last three days.
			for kind: StringName in [&"swordsman", &"archer", &"swordsman"]:
				state.hire(db, kind)
			for side: int in [center - spacing * 2, center + spacing * 2]:
				CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, side, &"arrow")
			StoryBot.spend_rest(db, state)  # invest the remaining salary in a prepared garrison
	assert_eq(state.phase, PHASE.VICTORY)
	assert_true(state.verified, "an honest campaign stays verified")
	assert_empty(state.audit())


## Set the reserve with ordinary preparation orders so the multi-day fixture exercises
## the supply loop rather than asking unposted troops to hold both gates from the well.
func _post_general_with_reserve(state: CampaignState, fort: SiegeFortress) -> void:
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var keep := preview.siege.keep.point
	var refuge := keep + Vector2(-110.0, 75.0)
	var offset: Array[int] = [0, -1, 1, -2, 2]
	var line := 0
	var middle := fort.segments.size() / 2
	for row in state.roster:
		if DataConvert.to_int(row["fit"]) <= 0:
			continue
		var id := DataConvert.to_int(row["id"])
		var def := db.get_unit(StringName(str(row["kind"])))
		if def.is_ranged():
			continue
		var spot := refuge
		if def.id != &"captain":
			var section := fort.segments[middle + offset[line % offset.size()] * fort.lane_stride]
			spot = fort.face(section, 0, 120.0 + (line / offset.size()) * 112.0)
			line += 1
		assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([id]), spot), "")


func _resupply_powder(state: CampaignState) -> void:
	var missing := maxi(0, state.powder_cap() - state.powder)
	var shipments := ceili(float(missing) / maxi(1, state.powder_shipment()))
	for i in shipments:
		var powder := state.powder
		var gold := state.gold
		var price := state.stock_price("powder")
		if not state.stock("powder").is_empty():
			return
		assert_eq(state.gold, gold - price, "one payment per powder shipment")
		assert_eq(state.powder, mini(state.powder_cap(), powder + state.powder_shipment()))


func _repair_frontage(state: CampaignState) -> void:
	var layout := SiegeBattle.new(db.siege, CampaignFort.field_for(db, state.fort))
	for section in CampaignPerimeter.count_sections(layout.fortress):
		for i in 3:
			if not (
				CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, section, &"").is_empty()
			):
				break


func test_legacy_ground_deployment_still_spans_both_front_gates() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	var replay := CampaignBattle.scenario(state, db)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase(CampaignDeployment.WELL_MUSTER)
	var world := BattleSetup.from_replay(db, replay)
	var wall := world.siege.fortress
	var first := world.squads[0]
	var second := world.squads[1]
	var fourth := world.squads[3]
	var distance := second.anchor.y - first.anchor.y
	assert_eq(wall.lane_stride, SiegeFortress.FRONT_MODULES_PER_LANE)
	assert_eq(distance, world.db.siege.number("section_depth"))
	assert_true(first.anchor.y <= wall.segments[wall.gate_index].center())
	var other_gate := wall.segments[wall.segments.size() - 1 - wall.gate_index]
	assert_true(fourth.anchor.y >= other_gate.center() - distance / 2.0)
	assert_empty(world.validate())


func test_buildings_upkeep_stockpiles_and_hiring_cap() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.squad_cap(), 19)
	assert_eq(state.roster.size(), 13)
	state.phase = PHASE.NIGHT
	state.gold = 0
	var food := TownLife.food_cost(state)
	assert_true(state.advance())
	var income := state.economy.income + state.economy.market_income
	var village := Settlement.village_tax(state)
	assert_eq(state.gold, income + village - food - 13 * state.economy.upkeep, "food, then upkeep")
	assert_false(state.hungry, "the market fed everyone")
	state.gold = state.economy.gold_limit
	for i in 10:
		state.stock("powder")
		state.stock("mana")
	assert_eq(state.powder, state.powder_cap())
	var crystals := db.rules.doctrine
	assert_eq(
		state.mana,
		crystals.start_crystals + crystals.market_daily[0] * crystals.market_pack,
		"the market sells a few packs of crystals a day"
	)
	assert_eq(state.stock("mana"), "The market has no more crystals today.")


## Powder is spent only when a shot launches; mages cast without mana (removed from the game).
func test_powder_spent_only_when_shots_launch_and_mages_cast_freely() -> void:
	var state := CampaignState.start(db, 89, 1, 0)
	state.powder = 1
	state.mana = 0
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	# Put both sides in the same open field: this test exercises ammunition, not cover.
	var frontage := world.siege.fortress.x + 350.0
	var rifle := world.spawn_squad(&"arquebusier", 0, Vector2(frontage, 100), Vector2.RIGHT)
	var mage := world.spawn_squad(&"fire_mage", 0, Vector2(frontage, 200), Vector2.RIGHT)
	var target := (
		world.spawn_squad(&"wight", 1, Vector2(frontage + 240, 150), Vector2.LEFT).members[0]
	)
	for i in 2:
		Combat.fire(world, rifle.members[0], target)
		Combat.fire(world, mage.members[0], target)
	assert_eq(world.supplies.powder, 0)
	assert_eq(world.projectiles.active.size(), 3, "one bullet, two spells")


func test_wounded_miss_the_next_day_and_checkpoint_migrates() -> void:
	var state := CampaignState.start(db, 123, 1, 7)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	var soldier := world.squads[0].members[0]
	var expected := world.squads[0].members.size()
	soldier.hp = 1
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.roster[0]["fit"], expected - 1)
	assert_true(state.advance())
	assert_eq(state.roster[0]["fit"], expected - 1)
	var save: Dictionary = JSON.parse_string(CampaignCodec.encode(state))
	save["version"] = 1
	var old: Dictionary = save["state"]
	old.erase("oaths")
	old.erase("prisoners")
	old.erase("phase")
	var loaded := CampaignCodec.decode(JSON.stringify(save), db)
	assert_true(loaded != null and loaded.day == 2 and loaded.oaths == 0)
	save["version"] = 2
	assert_true(CampaignCodec.decode(JSON.stringify(save), db) == null)
	state.phase = PHASE.NIGHT
	assert_true(state.advance())
	assert_eq(state.roster[0]["fit"], expected)


func test_general_recovers_at_dawn_without_an_infirmary() -> void:
	var state := CampaignState.start(db, 123, 1, 0)
	assert_false(state.working("infirmary"))
	var row: Dictionary
	for candidate: Dictionary in state.roster:
		if candidate["kind"] == "captain":
			row = candidate
			break
	if row.is_empty():
		state.reinforce(db.get_unit(&"captain"))
		row = state.roster.back()
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	var id := DataConvert.to_int(row["id"])
	var hero_id: int = world.supplies.deployment[id]
	var general := world.get_squad(hero_id).members[0]
	general.hp = 296
	general.withdrawing = true
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(row["fit"], 1, "the wounded General stays on duty")
	assert_eq(row["wounded"], [], "he does not use the infirmary")
	assert_eq(row[CampaignCasualties.RAID_HP], 296, "his wounds last until dawn")
	assert_true(state.advance())
	assert_eq(row["fit"], 1)
	assert_eq(row["wounded"], [])
	assert_true(CampaignBattle.begin(state, false))
	var next := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	var fresh_id: int = next.supplies.deployment[id]
	var fresh := next.get_squad(fresh_id).members[0]
	assert_eq(fresh.hp, fresh.max_hp, "dawn restores all health, not just recruitment eligibility")


func test_mines_and_warehouse_draw_from_the_campaign_supply() -> void:
	var state := CampaignState.start(db, 91, 1, 0)
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TRAP, 2, &"mine"), "")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	var trap: SiegeTrap = world.siege.traps.get(2)
	world.spawn_squad(&"militia", 1, trap.position, Vector2.LEFT)
	world.supplies.powder = 3
	SiegeHazards.update(world, world.siege)
	assert_false(trap.spent)
	world.supplies.powder = 30
	SiegeHazards.update(world, world.siege)
	assert_true(trap.spent)
	assert_eq(world.supplies.powder, 25)
	world.tick = SimWorld.TICK_RATE
	world.siege.powder_hp = 1
	world.siege.powder_heat = world.tick + 1
	SiegeHazards.update(world, world.siege)
	assert_eq(world.supplies.powder, 0)
	assert_true(world.supplies.warehouse_lost)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_false(state.buildings.has("warehouse"))
	assert_eq(state.build(db, "warehouse"), "")
	assert_true(DataConvert.to_int(state.fort["warehouse"]) > 0)


func test_campaign_replay_keeps_the_roster_supplies_and_fort() -> void:
	var state := CampaignState.start(db, 321, 1, 6)
	var replay := CampaignBattle.scenario(state)
	var world := BattleSetup.from_replay(db, replay)
	var copied := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	for i in 140:
		world.step()
		copied.step()
	assert_eq(copied.checksum(), world.checksum())
	assert_empty(copied.validate())


func _defend(state: CampaignState) -> bool:
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	for tick in world.siege.assault_end:
		# Unlike the former gate deployment, reserve squads now start at the well.
		# Use normal player orders to intercept a breach before it reaches the General.
		if world.tick % SimWorld.TICK_RATE == 1:
			StoryBot.use_heroes(world)
			if world.siege.phase == SiegeBattle.Phase.ASSAULT:
				VeteranCampaignBot.intercept(world, false)
		world.step()
		if tick % 200 == 0:
			assert_empty(world.validate())
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	if world.get_winner() != 0:
		fail(
			(
				"defense failed on day %d in phase %d (keep HP %d, General lost: %s)"
				% [state.day, state.phase, world.siege.keep.hp, str(world.player_captain_fell)]
			)
		)
		return false
	return CampaignBattle.settle(state, world)


func test_up_to_five_barracks_each_adding_squads_and_costing_more() -> void:
	var economy := db.rules.economy
	var state := CampaignState.start(db, 3, 1, 0)
	var base_cap := state.squad_cap()
	var last_price := 0
	for built in economy.max_barracks:
		assert_true(state.can_build("barracks"), "barracks %d can be built" % (built + 1))
		var price := state.building_price("barracks")
		assert_true(price > last_price, "each barracks costs more")
		last_price = price
		state.earn("assault", economy.gold_limit)
		assert_eq(state.build(db, "barracks"), "")
		assert_eq(state.building_count("barracks"), built + 1)
		assert_eq(state.squad_cap(), base_cap + economy.barracks_squads * (built + 1))
	assert_false(state.can_build("barracks"))
	state.earn("assault", economy.gold_limit)
	assert_eq(state.build(db, "barracks"), "This building is unavailable.")
	assert_eq(state.building_count("market"), 0)
	var keep := CampaignState.start(db, 3, 1, 0)
	keep.buildings["barracks"] = economy.max_barracks
	var loaded := CampaignCodec.decode(CampaignCodec.encode(keep), db)
	assert_true(loaded != null, "a keep with five barracks saves and loads")
	assert_eq(loaded.building_count("barracks"), economy.max_barracks)
	var legacy := CampaignState.new(economy)
	assert_true(CampaignCodec._read_buildings({"barracks": true}, legacy))
	assert_eq(legacy.building_count("barracks"), 1, "older saves had one barracks")
	assert_false(CampaignCodec._read_buildings({"barracks": economy.max_barracks + 1}, legacy))
	assert_false(CampaignCodec._read_buildings({"barracks": 0}, legacy))


func _late_ledger_fixture(name: String) -> CampaignState:
	var path := "res://tests/sim/fixtures/%s.json" % name
	return CampaignCodec.decode(FileAccess.get_file_as_string(path), db)


func test_actual_long_day_five_ledgers_are_not_discarded() -> void:
	# Unmodified signed campaigns reached through act1_play on owner 47. Ordinary day-five
	# preparations only; earlier bot grants are fully accounted and remain unverified.
	var cases := {
		"linden_gate_d5_ledger_earned": Vector2i(431, 4844),
		"linden_gate_d5_ledger_prepared": Vector2i(464, 474),
		"bellfoundry_d5_ledger_earned": Vector2i(405, 2919),
	}
	for name: String in cases:
		var state := _late_ledger_fixture(name)
		assert_true(state != null, name + " is a valid retry morning")
		if state == null:
			continue
		var expected: Vector2i = cases[name]
		assert_eq(state.day, 5)
		assert_eq(state.phase, PHASE.MORNING)
		assert_eq(state.ledger.entries.size(), expected.x)
		assert_eq(state.gold, expected.y)
		assert_eq(state.ledger.total(), state.gold)
		assert_empty(state.audit())
		assert_false(state.verified)
		var saved_again := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(saved_again != null)
		if saved_again != null:
			assert_eq(saved_again.ledger.to_array(), state.ledger.to_array())


func test_checkpoint_keeps_the_last_save_when_either_size_limit_is_exceeded() -> void:
	var state := _late_ledger_fixture("linden_gate_d5_ledger_prepared")
	assert_true(state != null)
	if state == null:
		return
	# Stress the supported ledger length; each debit is balanced by a test grant.
	while state.ledger.entries.size() < CampaignLedger.MAX_ENTRIES:
		state.pay("fort", 1)
		state.earn("bot_assist", 1)
	assert_eq(state.ledger.entries.size(), CampaignLedger.MAX_ENTRIES)
	assert_empty(state.audit())
	var path := "user://test-campaign-long-ledger.json"
	assert_eq(CampaignFile.save(state, path), OK)
	var last := FileAccess.get_file_as_string(path)
	assert_true(last.to_utf8_buffer().size() < CampaignFile.MAX_BYTES)
	var reopened := CampaignFile.load_checkpoint(db, path)
	assert_true(reopened != null)
	if reopened != null:
		assert_eq(reopened.ledger.to_array(), state.ledger.to_array())
		assert_eq(reopened.gold, state.gold)
	state.fort["serialization_padding"] = "x".repeat(CampaignFile.MAX_BYTES)
	assert_eq(CampaignFile.save(state, path), ERR_INVALID_DATA)
	assert_eq(FileAccess.get_file_as_string(path), last)
	state.fort.erase("serialization_padding")
	state.pay("fort", 1)
	assert_eq(CampaignFile.save(state, path), ERR_INVALID_DATA)
	assert_eq(CampaignCodec.decode(CampaignCodec.encode(state), db), null)
	assert_eq(FileAccess.get_file_as_string(path), last)
	assert_true(SaveJournal.is_latest(path, last))
	BattleSave.remove(path)


func test_day_five_long_ledger_survives_native_save_and_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var state := _late_ledger_fixture("linden_gate_d5_ledger_prepared")
	if state == null or not CampaignBattle.begin(state, false):
		fail("the authentic prepared morning must load and start")
		return
	var source := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, source)
	var owner := SimRunner.new(world, false)
	if not owner.begin_defense(state, 9501):
		fail("native defense must admit the prepared morning")
		return
	owner.start(1)
	owner.collect()
	assert_eq(world.cpp_ticks, 1)
	assert_empty(world.validate())
	var path := "user://test-campaign-day-five-native-save.json"
	assert_eq(BattleSave.write(world, source, 0, CampaignCodec.encode(state), "", path), OK)
	var save := BattleSave.read(path)
	BattleSave.remove(path)
	if save == null:
		fail("day-five battle save could not be read")
		return
	assert_true(save.latest)
	var restored := CampaignCodec.decode(save.campaign, db, true)
	if restored == null:
		fail("the embedded day-five campaign could not be restored")
		return
	assert_eq(restored.ledger.to_array(), state.ledger.to_array())
	assert_eq(restored.ledger.entries.size(), 464)
	assert_eq(restored.gold, state.gold)
	assert_empty(restored.audit())
	assert_false(restored.verified)
	var replayed := SimRunner.new(BattleSetup.from_replay(db, save.replay), false)
	if not replayed.begin_defense(restored, 9502):
		fail("Continue must use the C++ owner")
		return
	assert_true(
		replayed.live.restore(
			replayed.world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		)
	)
	assert_eq(replayed.world.cpp_ticks, 1)
	assert_eq(BattleSave.Proof.claim(replayed.world), save.checksum)
	assert_empty(replayed.world.validate())
