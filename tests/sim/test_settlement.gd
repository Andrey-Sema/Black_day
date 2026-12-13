extends TestCase
## The keep's townsfolk and drill grounds (0.16.0): houses and reservists, the quarry's crew
## in and out of battle, the tiltyard and the school; and the undead's fear and the
## necronomicon on the other side.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_house_brings_reservists_who_refill_and_earn() -> void:
	var state := _state()
	var first := _db.rules.settlement.house_first_reserve
	assert_eq(state.build(_db, "house"), "")
	assert_eq(state.reserve, first)
	assert_eq(Settlement.reserve_cap(state), _db.rules.settlement.house_caps[0])
	var row := _row(state, "swordsman")
	row["fit"] = 1
	assert_eq(Settlement.refill(state, _db, DataConvert.to_int(row["id"])), "")
	assert_eq(DataConvert.to_int(row["fit"]), 3, "two soldiers for a tier-2 squad")
	assert_eq(state.reserve, first - 1)
	var arquebus := _row(state, "arquebusier")
	arquebus["fit"] = 1
	var refused := Settlement.refill(state, _db, DataConvert.to_int(arquebus["id"]))
	assert_false(refused.is_empty(), "tier 4 needs level 3")
	assert_eq(state.build(_db, "market"), "", "a market feeds the town")
	state.phase = CampaignState.Phase.NIGHT
	var taxpayers := state.reserve
	assert_true(state.advance())
	var newcomers := _db.rules.settlement.house_daily_reserve * 3 / 2
	assert_eq(state.reserve, taxpayers + newcomers, "with a market half as many again come")
	assert_true(state.audit().is_empty(), str(state.audit()))
	var earned := 0
	for entry in state.ledger.entries:
		if entry["reason"] == "reservists":
			earned += DataConvert.to_int(entry["amount"])
	var town := _db.rules.town
	assert_true(earned >= taxpayers * town.tax_low and earned <= taxpayers * town.tax_high)


func test_the_village_pays_the_full_tax_even_after_a_night_raid() -> void:
	var state := _state()
	var rules := _db.rules.settlement
	assert_eq(Settlement.villagers(state), rules.village_folk[0], "a hamlet before any house")
	assert_eq(Settlement.village_tax(state), rules.village_folk[0] * rules.village_tax)
	state.build(_db, "house")
	assert_eq(Settlement.villagers(state), rules.village_folk[1], "the village grows with houses")
	var tax := Settlement.village_tax(state)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true), "night raids still happen")
	var raid := BattleSetup.from_replay(_db, CampaignBattle.scenario(state, _db))
	assert_true(raid.commander.raid)
	raid.siege.winner = 0
	assert_true(CampaignBattle.settle(state, raid))
	assert_true(state.advance())
	assert_eq(_earned(state, "village"), tax, "a raid does not reduce the village tax")
	assert_true(state.summary.contains("Village taxes: +%d gold" % tax), state.summary)
	assert_false(state.summary.contains("plundered"), state.summary)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(state.advance())
	assert_eq(_earned(state, "village"), tax * 2, "raid and quiet nights pay the same")
	assert_true(state.audit().is_empty(), str(state.audit()))


func test_house_levels_reach_higher_tiers() -> void:
	var state := _state()
	for i in 6:
		assert_eq(state.build(_db, "house"), "")
	assert_eq(state.building_count("house"), 6)
	assert_false(state.build(_db, "house").is_empty(), "six levels at most")
	var arquebus := _row(state, "arquebusier")
	arquebus["fit"] = 1
	assert_eq(Settlement.refill(state, _db, DataConvert.to_int(arquebus["id"])), "")
	assert_eq(DataConvert.to_int(arquebus["fit"]), 2, "one soldier above tier 2")


func test_the_quarry_crew_comes_from_the_reserve_and_mends_in_battle() -> void:
	var state := _state()
	state.build(_db, "house")
	state.build(_db, "quarry")
	assert_eq(Settlement.quarry_workers(state), 0, "nobody works it yet")
	assert_eq(Settlement.crew(state, 1), "")
	assert_eq(Settlement.quarry_workers(state), 1, "every worker mends (0.20.0)")
	assert_eq(Settlement.crew(state, 2), "")
	assert_eq(state.quarry_crew, 3)
	assert_eq(state.reserve, _db.rules.settlement.house_first_reserve - 3)
	assert_eq(Settlement.quarry_workers(state), 3)
	assert_eq(Settlement.crew(state, 9), "")
	assert_eq(state.quarry_crew, 6, "six townsfolk at most")
	assert_eq(Settlement.crew_cap(state), 6)
	assert_eq(Settlement.repair_bonus(state), _db.rules.settlement.quarry_repair_bonus)
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	world.siege = SiegeBattle.new(_db.siege, BattleSetup.FIELD)
	world.spawn_squad(&"militia", 0, Vector2(300, 300), Vector2.RIGHT)
	world.spawn_squad(&"militia", 1, Vector2(2900, 300), Vector2.LEFT)
	world.siege.quarry_workers = 1
	var section := world.siege.fortress.segments[1]
	section.hp -= 100
	var hurt := section.hp
	for i in SimWorld.TICK_RATE * 60:
		world.step()
	var mended := section.hp - hurt
	assert_true(mended >= 30 and mended <= 50, "about 40 a minute: %d" % mended)


func test_the_tiltyard_and_school_drill_two_squads_each() -> void:
	var state := _state()
	state.build(_db, "tiltyard")
	state.build(_db, "school")
	var archer := _row(state, "archer")
	var pike := _row(state, "pikeman")
	var archer_id := DataConvert.to_int(archer["id"])
	assert_false(Settlement.drill(state, _db, archer_id, "tiltyard").is_empty(), "shooters")
	assert_eq(Settlement.drill(state, _db, DataConvert.to_int(pike["id"]), "tiltyard"), "")
	assert_eq(Settlement.drill(state, _db, DataConvert.to_int(archer["id"]), "school"), "")
	assert_eq(pike[Settlement.DRILL], Settlement.TILTYARD)
	var swords := _row(state, "swordsman")
	assert_eq(Settlement.drill(state, _db, DataConvert.to_int(swords["id"]), "tiltyard"), "")
	var more := _rows(state, "swordsman")[1]
	var third := Settlement.drill(state, _db, DataConvert.to_int(more["id"]), "tiltyard")
	assert_false(third.is_empty(), "two squads at most")
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	var squad := world.spawn_squad(&"pikeman", 0, Vector2(300, 300), Vector2.RIGHT)
	Settlement.equip(world, squad, pike)
	assert_eq(squad.drill.damage_percent, 30)
	assert_eq(squad.drill.guard_percent, 15)
	assert_true(squad.drill.fearless)
	var shooters := world.spawn_squad(&"archer", 0, Vector2(300, 400), Vector2.RIGHT)
	Settlement.equip(world, shooters, archer)
	assert_eq(shooters.drill.flat_damage, 2)
	assert_eq(shooters.drill.crit, 3)
	assert_eq(shooters.drill.aim_percent, 12)


func test_drill_counts_in_blows_and_wounds() -> void:
	var drill := SquadDrill.new()
	drill.damage_percent = 30
	assert_eq(drill.strike(10), 13)
	drill.flat_damage = 2
	assert_eq(drill.strike(10), 15)
	drill.guard_percent = 15
	assert_eq(drill.endure(115), 100)
	drill.armor = 1
	assert_eq(drill.endure(115), 99)


func test_the_school_speeds_the_towers() -> void:
	assert_eq(SiegeWarfare.reload_ticks(7, 100), 93)
	assert_eq(SiegeWarfare.reload_ticks(0, 100), 100)


func test_the_undead_frighten_all_but_the_tiltyard_drilled() -> void:
	var world := SimWorld.new(_db, 3, BattleSetup.FIELD)
	world.morale = BattleMorale.new()
	var living := world.spawn_squad(&"swordsman", 0, Vector2(500, 300), Vector2.RIGHT)
	var dead := world.spawn_squad(&"bone_guard", 1, Vector2(640, 300), Vector2.LEFT)
	var fear := BattleMorale._pressure(world, living, dead, dead.anchor - living.anchor)
	assert_true(fear >= _db.rules.morale.undead_fear_pressure)
	SquadDrill.ensure(living).fearless = true
	var calm := BattleMorale._pressure(world, living, dead, dead.anchor - living.anchor)
	assert_eq(calm, fear - _db.rules.morale.undead_fear_pressure)


func test_the_necronomicon_raises_the_dead_where_most_lie() -> void:
	var world := BattleSetup.from_replay(_db, BattleSetup.commander_replay(21, 1, 0))
	world.step()
	var wall := world.siege.fortress
	var target := wall.segments[wall.segments.size() - 1]
	for i in 12:
		var spot := Vector2(wall.x + 60.0, target.center())
		world.add_corpse(SimCorpse.new(spot, _db.get_unit(&"militia"), 0, world.tick))
	assert_eq(EnemyNecronomicon.gravest(world, world.commander), target.index)
	var before := world.squads.size()
	var spent := world.commander.spent
	assert_eq(EnemyNecronomicon.rise(world, world.commander), 5)
	var necromancers := 0
	for index in range(before, world.squads.size()):
		var squad := world.squads[index]
		assert_eq(squad.assault_lane, target.index)
		necromancers += int(squad.def.id == &"necromancer")
	assert_eq(necromancers, 3)
	assert_eq(world.commander.spent, spent, "free")


func test_the_necronomicon_rolls_three_percent_every_three_seconds() -> void:
	var rules := _db.rules.stratagems
	assert_eq(rules.necronomicon_period_ticks, 66)
	var world := SimWorld.new(_db, 7, BattleSetup.FIELD)
	var hits := 0
	for i in 8000:
		world.tick = (i + 1) * rules.necronomicon_period_ticks
		hits += int(EnemyNecronomicon.roll(world) < rules.necronomicon_chance)
	var share := hits / 8000.0
	assert_true(share > 0.025 and share < 0.042, "share %.3f" % share)


func test_saves_keep_the_townsfolk_and_the_camp() -> void:
	var state := _state()
	state.build(_db, "house")
	state.build(_db, "quarry")
	Settlement.crew(state, 2)
	state.build(_db, "tiltyard")
	var pike := _row(state, "pikeman")
	Settlement.drill(state, _db, DataConvert.to_int(pike["id"]), "tiltyard")
	state.enemy_camp = {
		"buildings": ["smithy"],
		"tents": [{"branch": "swords", "level": 2, "spent": 280}],
		"stakes": 1,
		"day": 1
	}
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	assert_eq(loaded.reserve, state.reserve)
	assert_eq(loaded.quarry_crew, 2)
	assert_eq(loaded.building_count("house"), 1)
	assert_eq(_row(loaded, "pikeman")[Settlement.DRILL], Settlement.TILTYARD)
	assert_eq(EnemyCamp.read(loaded.enemy_camp).tents.size(), 1)


func _state() -> CampaignState:
	var state := CampaignState.start(_db, 77, 1, 0)
	state.earn("assault", 3000)  # room for every building in one morning
	return state


func _row(state: CampaignState, kind: String) -> Dictionary:
	return _rows(state, kind)[0]


func _rows(state: CampaignState, kind: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for row in state.roster:
		if str(row["kind"]) == kind:
			found.append(row)
	return found


func _earned(state: CampaignState, reason: String) -> int:
	var sum := 0
	for entry in state.ledger.entries:
		if entry["reason"] == reason:
			sum += DataConvert.to_int(entry["amount"])
	return sum
