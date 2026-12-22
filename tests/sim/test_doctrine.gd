extends TestCase
## Doctrines and mana crystals (0.18.0, Doctrine, DoctrineDrill, data/doctrine.json): five
## branches of ten ranks bought in turn with crystals; campaign effects, battle effects, ranks
## that only work in hard battles, the crystal economy, saves and the story's carry.

var db := GameDB.load_default(SimWorld.TICK_RATE)


func test_five_branches_of_ten_ranks_load_with_small_first_steps() -> void:
	var catalog := db.doctrine
	assert_empty(catalog.errors, "doctrine.json loads")
	assert_eq(catalog.ranks.size(), 5)
	for branch in DoctrineCatalog.BRANCHES:
		assert_eq(catalog.ranks[branch].size(), 10, branch)
		for i in 4:
			var early := catalog.rank_of(branch, i)
			assert_true(early.texts.is_empty(), "%s %d is a plain number" % [branch, i + 1])
			assert_false(early.hard, "%s %d works always" % [branch, i + 1])
		assert_true(catalog.rank_of(branch, 8).hard, "%s 9 works in hard battles only" % branch)
		for i in 10:
			assert_false(
				DoctrineText.describe(catalog, branch, i).is_empty(), "%s %d" % [branch, i]
			)
	var costs := db.rules.doctrine.rank_cost
	for i in range(1, costs.size()):
		assert_true(costs[i] > costs[i - 1], "every rank costs more than the one before")


func test_ranks_are_bought_in_turn_with_crystals_between_battles() -> void:
	var state := CampaignState.start(db, 5, 1, 0)
	var rules := db.rules.doctrine
	assert_eq(state.mana, rules.start_crystals, "a campaign opens with a few crystals")
	assert_eq(Doctrine.buy(state, db, "nonsense"), "Unknown doctrine.")
	state.mana = rules.rank_cost[0] + rules.rank_cost[1] - 1
	assert_eq(Doctrine.buy(state, db, "war"), "")
	assert_eq(Doctrine.rank(state.doctrine, "war"), 1)
	assert_eq(state.mana, rules.rank_cost[1] - 1)
	assert_eq(Doctrine.buy(state, db, "war"), "This rank costs %d crystals." % rules.rank_cost[1])
	state.mana = 1000
	for i in 9:
		assert_eq(Doctrine.buy(state, db, "war"), "")
	assert_eq(Doctrine.buy(state, db, "war"), "This doctrine is complete.")
	assert_eq(Doctrine.spent(rules, state.doctrine), _sum(rules.rank_cost))
	assert_true(CampaignBattle.begin(state, false))
	assert_eq(Doctrine.buy(state, db, "ledger"), "Study doctrines in the morning or at night.")


func test_campaign_effects_cut_prices_and_add_slots_gold_and_squads() -> void:
	var state := CampaignState.start(db, 6, 1, 0)
	var archer := db.get_unit(&"archer")
	var hire := state.hire_price(archer)
	var smithy := state.building_price("smithy")
	var cap := state.squad_cap()
	state.mana = 1000
	for i in 5:
		Doctrine.buy(state, db, "ledger")
	for i in 6:
		Doctrine.buy(state, db, "castle")
	for i in 7:
		Doctrine.buy(state, db, "war")
	assert_eq(state.hire_price(archer), hire - hire * 12 / 100, "bulk contracts: hiring -12 %")
	assert_eq(state.building_price("smithy"), smithy - smithy * 15 / 100, "master builders")
	assert_eq(state.squad_cap(), cap + 3, "recruiting sergeants: three more squads")
	assert_true(state.buildings.has("infirmary"), "master builders raise an infirmary")
	assert_true(_kinds(state).has("swordsman"))
	var free := _count(state, "swordsman")
	Doctrine.grant(state, db)
	assert_eq(_count(state, "swordsman"), free, "one free squad of a kind, not one a morning")
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(_entries(state, "treasury"), [250], "tally sticks: +250 gold every morning")
	assert_empty(state.audit(), "doctrine gold passes the ledger")


func test_royal_treasury_and_crystals_reward_a_battle_won() -> void:
	var state := CampaignState.start(db, 7, 1, 0)
	state.mana = 1000
	for i in 10:
		Doctrine.buy(state, db, "ledger")
	state.mana = 0
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.winner = 0
	for i in 3:
		world.supplies.record_kill(db.get_unit(&"fire_mage"), db.rules.doctrine)
	assert_eq(world.supplies.crystals, 3 * db.rules.doctrine.mage_crystals)
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(_entries(state, "treasury"), [2125], "the royal treasury pays 2125 a battle")
	var rules := db.rules.doctrine
	var least := rules.victory_crystals[0] + 3 * rules.mage_crystals + 1  # + crystal bursar
	assert_true(state.mana >= least, "%d crystals after the battle" % state.mana)
	assert_true(state.summary.contains("crystals"))
	assert_empty(state.audit())


func test_kill_crystals_are_capped_per_battle() -> void:
	var supplies := BattleSupplies.new({}, db.rules.economy)
	var rules := db.rules.doctrine
	for i in 40:
		supplies.record_kill(db.get_unit(&"fire_mage"), rules)
	assert_eq(supplies.crystals, rules.kill_crystal_cap)
	var plain := BattleSupplies.new({}, db.rules.economy)
	plain.record_kill(db.get_unit(&"pikeman"), rules)
	assert_eq(plain.crystals, 0, "ordinary soldiers drop no crystals")


func test_only_the_market_sells_crystals_a_few_packs_a_day() -> void:
	var state := CampaignState.start(db, 8, 1, 0)
	var rules := db.rules.doctrine
	state.gold = 5000
	assert_eq(state.stock("mana"), "Only the market sells mana crystals.")
	assert_eq(state.build(db, "market"), "")
	var price := Doctrine.market_price(state)
	assert_eq(price, rules.market_price)
	state.mana = 0
	for i in rules.market_daily[0]:
		assert_eq(state.stock("mana"), "")
	assert_eq(state.mana, rules.market_daily[0] * rules.market_pack)
	assert_eq(state.stock("mana"), "The market has no more crystals today.")
	state.mana = 100
	Doctrine.buy(state, db, "ledger")
	Doctrine.buy(state, db, "ledger")
	state.crystal_buys = 0
	var honest := rules.market_price - rules.market_price * 12 / 100
	assert_eq(Doctrine.market_price(state), honest, "honest scales: crystals 12 % cheaper")


func test_garrison_and_heroes_grow_stronger_and_the_attackers_weaker() -> void:
	var state := CampaignState.start(db, 9, 1, 0)
	state.mana = 1000
	for branch: String in ["war", "house", "lies", "castle"]:
		for i in 8:
			Doctrine.buy(state, db, branch)
	state.reinforce(db.get_unit(&"marshal"))
	var plain := CampaignState.start(db, 9, 1, 0)
	plain.reinforce(db.get_unit(&"marshal"))
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignBattle.begin(plain, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var before := BattleSetup.from_replay(db, CampaignBattle.scenario(plain, db))
	var pikeman := _first(world, &"pikeman", 0)
	assert_eq(pikeman.max_hp, pikeman.def.max_hp + 20 + 25, "full rations and veteran cadre")
	var drill := world.get_squad(pikeman.squad_id).drill
	assert_eq(drill.flat_damage, 2)
	assert_eq(drill.armor, 3)
	assert_eq(drill.crit, 3)
	var hero := _first(world, &"marshal", 0)
	assert_eq(hero.max_hp, hero.def.max_hp * 120 / 100 + 45, "sworn guard and rations")
	assert_true(world.siege.keep.max_hp > before.siege.keep.max_hp, "bastion design")
	assert_true(world.siege.wall_guard > before.siege.wall_guard)
	assert_true(world.commander.budget < before.commander.budget, "forged orders cut the purse")
	var enemy := world.commander.free_squad(world, &"swordsman", 0, Vector2(2000, 900))
	assert_true(enemy.drill != null and enemy.drill.damage_percent < 0, "tainted wells")
	assert_true(enemy.drill.resolve < 0, "rumours")


## Regression: sturdier towers and castle came back from a battle with more health than a
## save allows, and the story's checkpoint failed to load.
func test_a_save_after_a_battle_with_sturdier_towers_and_castle_loads() -> void:
	var state := CampaignState.start(db, 13, 1, 0)
	CampaignSupplyFixture.stock(db, state, 2)
	state.mana = 1000
	for i in 7:
		Doctrine.buy(state, db, "castle")
	var gate := (state.fort["walls"] as Array).size() / 2
	for offset: int in [-3, 3, -5, 5]:
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_TOWER, gate + offset, &"arrow")
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var tower: SiegeTower = world.siege.towers.values()[0]
	assert_true(tower.hp > tower.profile.hp, "the tower stands sturdier")
	assert_true(world.siege.keep.hp > SiegeKeep.capacity(world.siege.catalog, 0))
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_true(state.advance(), "a checkpoint is written in the morning")
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null, "the save after the battle loads")


func test_hard_ranks_sleep_outside_hard_battles() -> void:
	var state := CampaignState.start(db, 10, 1, 0)
	state.mana = 1000
	for i in 9:
		Doctrine.buy(state, db, "lies")
	var calm := Doctrine.battle_effects(state)
	state.challenge = 1
	var hard := Doctrine.battle_effects(state)
	assert_eq(
		DataConvert.to_int(hard.get("enemy_budget")) - DataConvert.to_int(calm.get("enemy_budget")),
		12,
		"agents in the war council only against hard waves"
	)


func test_doctrines_and_crystals_survive_a_save_and_travel_through_the_story() -> void:
	var state := CampaignState.start(db, 11, 1, 0)
	state.mana = 200
	Doctrine.buy(state, db, "house")
	Doctrine.buy(state, db, "lies")
	state.crystal_buys = 1
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null, "the save loads")
	assert_eq(copy.doctrine, state.doctrine)
	assert_eq(copy.mana, state.mana)
	assert_eq(copy.crystal_buys, 1)
	var profile := StoryProfile.new()
	var first := profile.unlocked(db.story)[0]
	var scene := profile.prepare(db, first)
	scene.mana = 77
	scene.doctrine = {"war": 3}
	scene.phase = CampaignState.Phase.VICTORY
	assert_true(profile.record_victory(db))
	var next := profile.prepare(db, profile.unlocked(db.story)[0])
	assert_true(next != null)
	assert_eq(next.doctrine, {"war": 3}, "ranks travel to the next scene")
	assert_true(next.mana >= 77, "crystals travel too")


func test_the_window_shows_the_branches_and_buys_through_requests() -> void:
	var state := CampaignState.start(db, 12, 1, 0)
	state.mana = 50
	var window := DoctrineWindow.new()
	tree.root.add_child(window)
	var asked: Array = []
	window.requested.connect(
		func(action: String, argument: String) -> void: asked.append([action, argument])
	)
	window.refresh(state, db)
	window.listen("doctrines", "")
	assert_true(window.visible)
	assert_true(window._crystals.text.contains("50"))
	window._select(1)
	window._study.pressed.emit()
	assert_eq(asked, [["doctrine", "war"]])
	assert_true(window._market.disabled, "no market, no crystals")
	window.free()


static func _sum(values: Array[int]) -> int:
	var total := 0
	for value in values:
		total += value
	return total


static func _kinds(state: CampaignState) -> PackedStringArray:
	var kinds := PackedStringArray()
	for row in state.roster:
		kinds.append(str(row["kind"]))
	return kinds


static func _count(state: CampaignState, kind: String) -> int:
	return _kinds(state).count(kind)


static func _first(world: SimWorld, kind: StringName, team: int) -> SimUnit:
	for unit in world.units:
		if unit.def.id == kind and unit.team == team:
			return unit
	return null


static func _entries(state: CampaignState, reason: String) -> Array[int]:
	var amounts: Array[int] = []
	for entry in state.ledger.entries:
		if str(entry["reason"]) == reason:
			amounts.append(DataConvert.to_int(entry["amount"]))
	return amounts
