extends TestCase

const PHASE := CampaignState.Phase
const SAVE_TEST: String = "user://test-campaign-checkpoint.json"

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_three_days_raid_checkpoint_and_economy_cap() -> void:
	var state := CampaignState.start(db, 87, 0, AssaultDirector.Oath.NIGHT_RAIDS)
	var walls: Array = state.fort["walls"]
	var gate := walls.size() / 2
	var full := CampaignState.start(db, 87, 0, 0)
	assert_eq(full.squad_cap(), 15, "fifteen squads without barracks")
	while full.roster.size() < full.squad_cap():
		full.reinforce(db.get_unit(&"archer"))
	assert_eq(full.hire(db, &"archer"), "No space for this squad.")
	assert_eq(state.build(db, "smithy"), "")
	assert_eq(CampaignFort.change(state, db, SiegeCommand.Action.UPGRADE_POWER, gate, &""), "")
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, gate - 1, &"arrow"), ""
	)
	for day in range(1, state.economy.days + 1):
		assert_eq(state.day, day)
		assert_true(CampaignBattle.begin(state, false))
		if not _defend(state):
			return
		if day < state.economy.days:
			assert_true(CampaignBattle.raid_due(state))
			assert_true(CampaignBattle.begin(state, true))
			if not _defend(state):
				return
		state.ransom()
		assert_true(state.advance())
		assert_true(state.roster.size() <= 15)
		assert_true(state.gold <= state.economy.gold_limit)
		assert_true(state.powder <= state.powder_cap())
		assert_eq(CampaignFile.save(state, SAVE_TEST), OK)
		var loaded := CampaignFile.load_checkpoint(db, SAVE_TEST)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_TEST))
		if loaded == null:
			fail("failed to reload day %d" % day)
			return
		assert_eq(CampaignCodec.encode(loaded), CampaignCodec.encode(state))
		state = loaded
		if state.can_manage():
			for i in 3:
				CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, gate, &"")
				CampaignFort.change(state, db, SiegeCommand.Action.REPAIR, gate - 1, &"")
			CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, gate, &"cannon")
			state.stock("powder")
	assert_eq(state.phase, PHASE.VICTORY)
	assert_true(state.verified, "an honest campaign stays verified")
	assert_empty(state.audit())


func test_buildings_upkeep_stockpiles_and_hiring_cap() -> void:
	var state := CampaignState.start(db, 87, 0, 0)
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(state.hire(db, &"archer"), "")
	assert_eq(state.build(db, "market"), "")
	assert_eq(state.squad_cap(), 18)
	assert_eq(state.roster.size(), 13)
	state.phase = PHASE.NIGHT
	state.gold = 0
	assert_true(state.advance())
	var income := state.economy.income + state.economy.market_income
	assert_eq(state.gold, income - 13 * state.economy.upkeep)
	state.gold = state.economy.gold_limit
	for i in 10:
		state.stock("powder")
		state.stock("mana")
	assert_eq(state.powder, state.powder_cap())
	assert_eq(state.mana, state.mana_cap())


func test_powder_and_mana_spent_only_when_shots_launch() -> void:
	var state := CampaignState.start(db, 89, 1, 0)
	state.powder = 1
	state.mana = state.economy.mana_per_cast  # one cast
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state))
	var rifle := world.spawn_squad(&"arquebusier", 0, Vector2(870, 50), Vector2.RIGHT)
	var mage := world.spawn_squad(&"fire_mage", 0, Vector2(870, 500), Vector2.RIGHT)
	var target := world.spawn_squad(&"wight", 1, Vector2(1190, 100), Vector2.LEFT).members[0]
	for i in 2:
		Combat.fire(world, rifle.members[0], target)
		Combat.fire(world, mage.members[0], target)
	assert_eq(world.supplies.powder, 0)
	assert_eq(world.supplies.mana, 0)
	assert_eq(world.projectiles.active.size(), 2)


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
		world.step()
		if tick % 200 == 0:
			assert_empty(world.validate())
		if world.get_winner() != SimWorld.NO_WINNER:
			break
	if world.get_winner() != 0:
		fail("defense failed on day %d in phase %d" % [state.day, state.phase])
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


func test_income_houses_cost_250_each_and_pay_once_per_battle() -> void:
	var house := CampaignState.INCOME_HOUSE
	var state := CampaignState.start(db, 72, 0, 0)
	var opening := state.gold
	assert_eq(state.building_limit(house), 2)
	assert_eq(state.house_income(6, true), 0)
	assert_eq(state.build(db, house), "")
	assert_eq(state.gold, opening - 250)
	assert_eq(state.house_income(6, true), 72)
	assert_eq(state.build(db, house), "")
	assert_eq(state.build(db, house), "This building is unavailable.")
	assert_eq(state.gold, opening - 500)
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null and copy.building_count(house) == 2)
	assert_false(CampaignCodec._read_buildings({house: 3}, state))
	assert_false(CampaignCodec._read_buildings({house: 1.4}, state))
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var squad := world.spawn_squad(&"militia", 1, Vector2(1500, 400), Vector2.LEFT, 3)
	for unit in squad.members:
		Combat.apply_damage(world, unit, 1000, Vector2.ZERO)
		Combat.apply_damage(world, unit, 1000, Vector2.ZERO)
	var defender := world.squads[0].members[0]
	Combat.apply_damage(world, defender, 1000, Vector2.ZERO)
	assert_eq(world.supplies.kills, 3)
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.ledger.entries.back()["reason"], "house_assault")
	assert_eq(state.ledger.entries.back()["amount"], 132)
	assert_false(CampaignBattle.settle(state, world), "settlement is idempotent")
	assert_true(CampaignBattle.begin(state, true))
	var raid := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	raid.supplies.kills = 4
	raid.siege.winner = 0
	assert_true(CampaignBattle.settle(state, raid))
	assert_eq(state.ledger.entries.back()["reason"], "house_raid")
	assert_eq(state.ledger.entries.back()["amount"], 16, "the raid adds kills, not a second day")
	assert_empty(state.audit())
	assert_true(state.advance())
	assert_true(CampaignBattle.begin(state, false))
	var defeat := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	defeat.supplies.kills = 20
	defeat.siege.winner = 1
	var before_defeat := state.gold
	assert_true(CampaignBattle.settle(state, defeat))
	assert_eq(state.gold, mini(before_defeat + 80, state.economy.gold_limit))
	assert_eq(state.ledger.entries.back()["reason"], "house_defeat")
	assert_empty(state.audit())


func test_income_houses_pay_daily_bonus_on_the_final_assault() -> void:
	var state := CampaignState.start(db, 73, 0, 0)
	assert_eq(state.build(db, CampaignState.INCOME_HOUSE), "")
	state.day = state.duration
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.ledger.entries.back()["amount"], 60)
	assert_true(state.advance())
	assert_eq(state.phase, PHASE.VICTORY)
	assert_empty(state.audit())
