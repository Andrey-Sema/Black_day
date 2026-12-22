extends TestCase
## Town life (0.17.0): taxes, food from the market and hunger, the market's stall, the
## cathedral, the armory, the mercenary camp, and bigger squads on the wall walk.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_housing_capacity_increases_through_six_levels() -> void:
	var state := _state()
	var caps: Array[int] = []
	for level in 6:
		assert_eq(state.build(_db, "house"), "")
		caps.append(Settlement.reserve_cap(state))
	assert_eq(caps, [12, 20, 24, 30, 36, 42] as Array[int])


func test_every_townsman_pays_ten_or_fifteen_gold_and_more_with_a_cathedral() -> void:
	var state := _state()
	state.reserve = 24
	var tax := TownLife.tax(state)
	assert_true(tax >= 24 * 10 and tax <= 24 * 15, "10–15 gold each: %d" % tax)
	assert_true(tax > 24 * 10 and tax < 24 * 15, "both rates turn up among 24: %d" % tax)
	assert_eq(state.build(_db, "cathedral"), "")
	var blessed := TownLife.tax(state)
	assert_true(blessed > tax, "the cathedral's tithe: %d > %d" % [blessed, tax])
	assert_true(blessed <= 24 * 20)


func test_without_a_market_the_houses_empty_and_the_garrison_goes_hungry() -> void:
	var state := _state()
	state.build(_db, "house")
	state.reserve = 12
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_true(state.hungry, "no market, no food")
	var settle := _db.rules.settlement
	var town := _db.rules.town
	var left := 12 - state.reserve
	assert_true(left >= town.hungry_loss_min - settle.house_daily_reserve, "lost %d" % left)
	assert_true(left <= town.hungry_loss_max, "lost %d" % left)
	assert_true("hungry" in state.summary, state.summary)
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var squad := _garrison(world)
	assert_true(squad.drill != null and squad.drill.damage_percent <= -town.hunger_percent)
	assert_true(squad.drill.guard_percent - SideStats.PLAYER_DEFENSE <= -town.hunger_percent)


func test_the_market_feeds_everyone_for_gold_and_fills_the_houses_faster() -> void:
	var state := _state()
	state.build(_db, "house")
	state.build(_db, "market")
	state.reserve = 4
	var mouths := TownLife.population(state) + TownLife.soldiers(state)
	assert_eq(TownLife.food_cost(state), (mouths * 4 + 9) / 10, "0.4 gold a mouth, rounded up")
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_false(state.hungry)
	assert_eq(state.reserve, 4 + 3, "2 a morning, 50% faster with a market")
	var cost := TownLife.food_cost(state)  # the newcomers ate too
	var food := 0
	for entry in state.ledger.entries:
		if entry["reason"] == "food":
			food -= DataConvert.to_int(entry["amount"])
	assert_eq(food, cost)
	assert_empty(state.audit())


func test_a_market_without_gold_for_food_leaves_the_garrison_hungry() -> void:
	var state := _state()
	state.build(_db, "market")
	state.pay("hire", state.gold)
	assert_eq(TownLife.feed(state), 0)
	assert_true(state.hungry)


func test_the_stall_of_a_market_of_rank_two_sells_its_offers_once() -> void:
	var state := _state()
	assert_eq(state.build(_db, "market"), "")
	assert_eq(
		state.stall.size(), _db.rules.town.stall_basic_offers, "rank I has four merchant lots"
	)
	assert_eq(state.building_price("market"), _db.rules.town.market_upgrade_cost)
	assert_eq(state.build(_db, "market"), "", "the second rank needs no new plot")
	assert_eq(state.building_count("market"), 2)
	assert_eq(state.stall.size(), _db.rules.town.stall_offers)
	var kinds: Dictionary[String, bool] = {}
	for offer in state.stall:
		assert_true(TownLife.valid_offer(offer), str(offer))
		kinds[str(offer["kind"])] = true
	var count := state.stall.size()
	assert_eq(TownLife.buy(state, 0), "")
	assert_eq(state.stall.size(), count - 1, "an offer sells once")
	assert_empty(state.audit())


func test_a_voucher_cuts_one_building_once() -> void:
	var state := _state()
	var full := state.building_price("cathedral")
	state.vouchers["cathedral"] = 30
	assert_eq(state.building_price("cathedral"), TownLife.reduced_price(full - full * 30 / 100))
	var before := state.gold
	assert_eq(state.build(_db, "cathedral"), "")
	assert_eq(before - state.gold, TownLife.reduced_price(full - full * 30 / 100))
	assert_false(state.vouchers.has("cathedral"), "used up")


func test_voucher_and_book_offers_follow_the_rules() -> void:
	var state := _state()
	state.build(_db, "market")
	state.build(_db, "market")
	var town := _db.rules.town
	for day in 40:
		state.day = 1 + day % 3
		state.days_before = day
		TownLife.open_stall(state)
		for offer in state.stall:
			match str(offer["kind"]):
				"voucher":
					var percent := DataConvert.to_int(offer["percent"])
					assert_true(percent >= town.voucher_min_percent)
					assert_true(percent <= town.voucher_max_percent)
					var saved := state.building_price(str(offer["target"])) * percent / 100
					assert_eq(
						DataConvert.to_int(offer["price"]),
						maxi(1, saved * town.voucher_price_percent / 100)
					)
				"book":
					assert_true(TownLife.valid_stats(offer["stats"]))


func test_a_book_teaches_its_branch_two_qualities_and_steadiness() -> void:
	var state := _state()
	state.books["shooters"] = ["damage", "aim"]
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var town := _db.rules.town
	var taught := 0
	for squad in world.squads:
		if squad.team != 0:
			continue
		if squad.def.branch == &"shooters":
			taught += 1
			assert_true(squad.drill.damage_percent >= town.book_percent)
			assert_true(squad.drill.aim_percent >= town.book_percent)
			assert_eq(squad.drill.steady, town.book_ward_percent)
		elif squad.drill != null:
			assert_eq(squad.drill.steady, 0, "other branches learn nothing")
	assert_true(taught > 0)


func test_the_cathedral_steadies_the_garrison_and_wards_off_the_undead() -> void:
	var state := _state()
	assert_eq(state.build(_db, "cathedral"), "")
	var world := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	var squad := _garrison(world)
	var town := _db.rules.town
	assert_eq(squad.drill.undead_ward, town.cathedral_undead_ward_percent)
	assert_true(squad.drill.resolve >= squad.def.morale * town.cathedral_morale_percent / 100)
	var wight := _db.get_unit(&"wight")
	var archer := _db.get_unit(&"archer")
	assert_eq(SquadDrill.ward(wight, squad, 100), 100 - town.cathedral_undead_ward_percent)
	assert_eq(SquadDrill.ward(archer, squad, 100), 100, "the living strike as hard")


func test_the_armory_forges_kits_that_make_hiring_cheaper() -> void:
	var state := _state()
	var def := _db.get_unit(&"militia")
	var price := state.hire_price(def)
	CampaignSupplyFixture.commission(_db, state)
	CampaignSupplyFixture.stock(_db, state)
	assert_eq(state.build(_db, "armory"), "")
	var town := _db.rules.town
	assert_eq(state.kits, town.armory_daily_kits, "the first kits come with the armory")
	assert_eq(state.hire_price(def), price * (100 - town.armory_kit_percent) / 100)
	state.dismiss(DataConvert.to_int(state.roster[0]["id"]))
	var before := state.gold
	assert_eq(state.hire(_db, &"militia"), "")
	assert_eq(before - state.gold, price * (100 - town.armory_kit_percent) / 100)
	assert_eq(state.kits, town.armory_daily_kits - 1)
	state.kits = 0
	assert_eq(state.hire_price(def), price, "no kits, no discount")


func test_the_mercenary_camp_sends_two_squads_a_day_past_the_tier_requirements() -> void:
	var state := _state()
	for i in 4:
		state.dismiss(DataConvert.to_int(state.roster[0]["id"]))
	var cuirassier := _db.get_unit(&"cuirassier")
	assert_false(state.hire(_db, &"cuirassier").is_empty(), "no camp, no mercenaries")
	assert_false(state.hire(_db, &"gendarme").is_empty(), "our tier 5 needs the castle")
	assert_eq(state.build(_db, "mercenary_camp"), "")
	assert_eq(CampaignEvents.hire_lock(state, cuirassier), "", "past the castle's rank")
	assert_eq(state.hire(_db, &"cuirassier"), "")
	assert_eq(state.hire(_db, &"landsknecht"), "")
	assert_false(state.hire(_db, &"routier").is_empty(), "two a day")
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(state.mercenaries_today, 0, "the camp opens anew each morning")


func test_mercenaries_are_dearer_stronger_and_less_steady_than_their_counterparts() -> void:
	var pairs: Dictionary[StringName, StringName] = {
		&"routier": &"militia",
		&"hobelar": &"scout_rider",
		&"longbowman": &"archer",
		&"gallowglass": &"billman",
		&"arbalester": &"crossbowman",
		&"stradiot": &"reiter",
		&"landsknecht": &"greatsword",
		&"janissary": &"arquebusier",
		&"cuirassier": &"gendarme",
	}
	assert_eq(pairs.size(), 9)
	for id: StringName in pairs:
		var merc := _db.get_unit(id)
		var own := _db.get_unit(pairs[id])
		assert_true(merc.has_tag(&"mercenary"), str(id))
		assert_eq(merc.tier, own.tier, str(id))
		assert_eq(merc.squad_size, own.squad_size, str(id))
		assert_true(merc.cost_gold >= own.cost_gold * 14 / 10, "%s dearer" % id)
		assert_true(absf(float(merc.max_hp) / own.max_hp - 1.14) < 0.02, "%s health" % id)
		assert_true(absf(float(merc.damage) / own.damage - 1.14) < 0.06, "%s damage" % id)
		assert_true(absf(float(merc.morale) / own.morale - 0.82) < 0.02, "%s morale" % id)


func test_mercenaries_leave_the_field_after_losing_seventy_percent() -> void:
	var world := SimWorld.new(_db, 5, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	var squad := world.spawn_squad(&"routier", 0, Vector2(400, 400), Vector2.RIGHT)
	assert_eq(squad.members.size(), 8)
	for i in 5:
		squad.members[i].hp = 0
		squad.members[i].state = SimUnit.State.DEAD
	world.step()
	assert_eq(squad.members.size(), 3)
	assert_false(TownDrill.mercenaries_quit(world, squad), "5 of 8 lost: still paid for")
	squad.members[0].hp = 0
	squad.members[0].state = SimUnit.State.DEAD
	world.step()
	assert_true(TownDrill.mercenaries_quit(world, squad), "6 of 8 lost")
	world.morale.assess(world, squad)
	assert_true(squad.routed and squad.broken, "they leave for good")


func test_a_big_squad_on_the_wall_walk_stands_in_ranks_within_its_section() -> void:
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	var section := world.siege.fortress.segments[1]
	var squad := world.spawn_squad(&"archer", 0, Vector2(300, 300), Vector2.RIGHT)
	assert_eq(squad.members.size(), 8)
	world.siege.mount(world, squad, section)
	assert_true(squad.files() < 8, "eight archers do not fit one rank: %d" % squad.files())
	for unit in squad.members:
		assert_true(unit.pos.y >= section.band.x and unit.pos.y <= section.band.y)
	var spots: Dictionary[Vector2i, bool] = {}
	for unit in squad.members:
		spots[Vector2i(squad.slot_position(unit.slot_index).round())] = true
	assert_eq(spots.size(), 8, "every archer has a spot of his own")
	world.siege.dismount(world, squad, 0)
	assert_eq(squad.files(), 8, "back on the ground: one rank again")


func test_town_state_survives_a_save() -> void:
	var state := _state()
	state.build(_db, "market")
	state.build(_db, "market")
	state.build(_db, "armory")
	state.vouchers["guild"] = 25
	state.books["swords"] = ["damage", "morale"]
	state.hungry = true
	state.mercenaries_today = 1
	var text := CampaignCodec.encode(state)
	var loaded := CampaignCodec.decode(text, _db)
	assert_true(loaded != null)
	assert_eq(CampaignCodec.encode(loaded), text)
	assert_eq(loaded.kits, state.kits)
	assert_eq(loaded.stall.size(), state.stall.size())
	assert_true(loaded.hungry)


func _state() -> CampaignState:
	var state := CampaignState.start(_db, 77, 1, 0)
	state.earn("assault", 8000)  # room for every building in one morning
	return state


func _garrison(world: SimWorld) -> SimSquad:
	for squad in world.squads:
		if squad.team == 0 and not squad.def.has_tag(&"hero"):
			return squad
	return null


func test_market_books_have_the_same_reduced_quote_and_checkout_without_index_drift() -> void:
	var state := _state()
	assert_eq(state.build(_db, "market"), "")
	(
		state
		. stall
		. assign(
			[
				{"kind": "book", "target": "swords", "stats": ["damage", "health"], "price": 100},
				{"kind": "voucher", "target": "cathedral", "percent": 25, "stats": [], "price": 35},
			]
		)
	)
	assert_eq(TownLife.offer_price(state.stall[0]), 75)
	var cash := state.gold
	assert_eq(TownLife.buy_named(state, "book:swords"), "")
	assert_eq(cash - state.gold, 75)
	assert_false(TownLife.buy_named(state, "book:swords").is_empty())
	assert_eq(state.stall.size(), 1, "a stale event does not buy the next lot")
	assert_eq(state.gold, cash - 75)
	assert_empty(state.audit())


func test_voucher_purchase_basis_survives_save_and_limits_the_refund() -> void:
	var state := _state()
	state.vouchers["cathedral"] = 39
	var price := state.building_price("cathedral")
	assert_eq(state.build(_db, "cathedral"), "")
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var point := Vector2.INF
	for row: Dictionary in loaded.fort["buildings"] as Array:
		if str(row["kind"]) == "cathedral":
			point = CampaignBuildings.point_of(row)
	assert_true(point.is_finite())
	var before := loaded.gold
	assert_eq(CampaignDemolition.work(loaded, _db, point), "")
	assert_eq(loaded.gold - before, price * loaded.economy.demolish_refund_percent / 100)
	assert_true(loaded.gold - before < price)
	assert_empty(loaded.audit())


func test_market_shipments_are_larger_only_in_the_keep_market() -> void:
	var state := CampaignState.start(_db, 23, 1, 0)
	state.earn("assault", 8000)
	state.powder = 0
	assert_eq(state.stock("powder"), "")
	assert_eq(state.powder, 65, "the standard supply stays unchanged without the market")
	assert_eq(state.build(_db, "market"), "")
	var gold := state.gold
	assert_eq(state.stock("powder"), "")
	assert_eq(state.powder, 65 + 130)
	assert_eq(state.gold, gold - state.stock_price("powder"))
	var mana := state.mana
	assert_eq(state.stock("mana"), "")
	assert_eq(state.mana, mana + 3)
	assert_eq(state.crystal_buys, 1)


func test_market_preorder_survives_save_and_only_delivers_once_at_dawn() -> void:
	var state := CampaignState.start(_db, 24, 1, 0)
	state.earn("assault", 8000)
	assert_eq(state.build(_db, "market"), "")
	var gold := state.gold
	assert_eq(TownLife.reserve_stall(state, "powder"), "")
	assert_true(not TownLife.reserve_stall(state, "book").is_empty())
	assert_eq(state.gold, gold, "payment happens at purchase, not reservation")
	assert_eq(TownLife.write(state)["preorder"], "powder")
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(restored != null)
	assert_eq(restored.market_preorder, "powder")
	for current: CampaignState in [state, restored]:
		current.day += 1
		TownLife.morning(current)
		assert_eq(current.market_preorder, "")
		assert_eq(current.stall.size(), _db.rules.town.stall_basic_offers)
		assert_eq(current.stall[0]["kind"], "powder")
		assert_eq(TownLife.offer_price(current.stall[0]), 20)
		assert_eq(
			(
				current
				. stall
				. filter(func(offer: Dictionary) -> bool: return offer["kind"] == "powder")
				. size()
			),
			1
		)
	assert_eq(restored.stall, state.stall, "the save preserves deterministic delivery")
	restored.powder = 0
	gold = restored.gold
	assert_eq(TownLife.buy_named(restored, "powder:"), "")
	assert_eq(restored.powder, 195)
	assert_eq(restored.gold, gold - 20)
	assert_true(not TownLife.buy_named(restored, "powder:").is_empty())


func test_reserved_crystals_discount_stays_inside_the_regular_buy_limit() -> void:
	var state := _state()
	assert_eq(state.build(_db, "market"), "")
	var cap := state.doctrine_rules.market_daily[0]
	state.crystal_buys = cap
	assert_eq(TownLife.reserve_stall(state, "mana"), "", "tomorrow has fresh capacity")
	state.crystal_buys = 0
	state.day += 1
	TownLife.morning(state)
	assert_eq(state.stall[0]["kind"], "mana")
	assert_eq(TownLife.offer_price(state.stall[0]), 112)
	var gold := state.gold
	var mana := state.mana
	assert_eq(TownLife.buy_named(state, "mana:"), "")
	assert_eq(state.mana, mana + 3)
	assert_eq(state.gold, gold - 112)
	assert_eq(state.crystal_buys, 1)
	assert_true(not TownLife.buy_named(state, "mana:").is_empty())
