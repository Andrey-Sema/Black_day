extends TestCase
## Economy and save coverage before any user-interface state is allowed to drive the result.

var _db: GameDB


func before_each() -> void:
	_db = GameDB.load_default(SimWorld.TICK_RATE)


func _morning() -> CampaignState:
	var state := CampaignState.start(_db, 71328, AssaultDirector.Difficulty.RECRUIT, 0)
	state.open_balance("carry", 18000)
	assert_eq(state.build(_db, "market"), "")
	return state


func test_market_is_pure_upgrades_one_slot_and_keeps_sold_stock_until_genuine_dawn() -> void:
	var state := _morning()
	var equipment := state.captains.equipment
	var original := CampaignCodec.encode(state)
	var first := equipment.offers(state, _db)
	assert_eq(first.size(), 2)
	assert_eq(equipment.offers(state, _db), first)
	assert_eq(CampaignCodec.encode(state), original)
	var quote := StringName(str(first[0]["kind"]))
	var price: int = _db.captain_equipment.by_id[quote].price
	var gold := state.gold
	assert_eq(equipment.buy(state, _db, 0, quote), "")
	assert_eq(state.gold, gold - price)
	assert_false(equipment.buy(state, _db, 0, quote).is_empty())
	assert_eq(state.gold, gold - price)
	assert_eq(state.build(_db, "market"), "")
	var expanded := equipment.offers(state, _db)
	assert_eq(expanded.size(), 3)
	assert_eq(expanded[0]["kind"], first[0]["kind"])
	assert_eq(expanded[1], first[1])
	assert_true(DataConvert.to_bool(expanded[0]["sold"]))
	var save := CampaignCodec.encode(state)
	var envelope: Dictionary = JSON.parse_string(save)
	assert_eq(DataConvert.to_int(envelope["version"]), CampaignCodec.VERSION)
	var again := CampaignCodec.decode(save, _db)
	assert_true(again != null)
	if again == null:
		return
	assert_eq(again.captains.equipment.offers(again, _db), expanded)
	assert_eq(again.captains.equipment.items[1].kind, quote)
	again.phase = CampaignState.Phase.NIGHT
	assert_eq(again.captains.equipment.offers(again, _db), expanded)
	assert_true(again.advance())
	assert_false(DataConvert.to_bool(again.captains.equipment.offers(again, _db)[0]["sold"]))
	assert_eq(again.captains.equipment.items.size(), 1)
	assert_empty(again.audit())


func test_forge_charges_once_rejects_market_only_and_restores_its_second_daily_attempt() -> void:
	var state := _morning()
	assert_eq(state.build(_db, "smithy"), "")
	assert_eq(state.build(_db, "smithy"), "")
	assert_eq(CampaignSmithy.buys_metal(state), "")
	assert_eq(CampaignSmithy.buys_metal(state), "")
	var equipment := state.captains.equipment
	var before := CampaignCodec.encode(state)
	for invalid: StringName in [&"ring", &"pendant", &"cloak"]:
		assert_false(equipment.craft(state, _db, invalid).is_empty())
		assert_eq(CampaignCodec.encode(state), before)
	var identical := CampaignCodec.decode(before, _db)
	assert_true(identical != null)
	var funds := state.gold
	var metal := state.metal
	for _i in 2:
		assert_eq(equipment.craft(state, _db), "")
	assert_eq(state.gold, funds - 300)
	assert_eq(state.metal, metal - 4)
	assert_eq(equipment.attempts_used(state), 2)
	if identical != null:
		var repeated := identical.captains.equipment
		assert_eq(repeated.craft(identical, _db), "")
		assert_eq(repeated.craft(identical, _db), "")
		assert_eq(repeated.write(), equipment.write())
	for id: int in [1, 2]:
		var def: PlayerCaptainEquipmentCatalog.Entry = _db.captain_equipment.by_id[
			equipment.items[id].kind
		]
		assert_true(def.slot in PlayerCaptainEquipmentCatalog.FORGE)
	var after := CampaignCodec.encode(state)
	assert_eq(equipment.craft(state, _db), PlayerCaptainEquipment.FORGE_TIRED)
	assert_eq(CampaignCodec.encode(state), after)
	var restored := CampaignCodec.decode(after, _db)
	assert_true(restored != null)
	if restored == null:
		return
	var gear := restored.captains.equipment
	assert_eq(gear.items[1].kind, equipment.items[1].kind)
	assert_eq(gear.items[2].kind, equipment.items[2].kind)
	assert_eq(gear.craft(restored, _db), PlayerCaptainEquipment.FORGE_TIRED)
	restored.phase = CampaignState.Phase.NIGHT
	assert_eq(gear.craft(restored, _db), PlayerCaptainEquipment.FORGE_TIRED)
	assert_true(restored.advance())
	assert_eq(gear.attempts_used(restored), 0)
	assert_eq(CampaignSmithy.buys_metal(restored), "")
	assert_eq(gear.craft(restored, _db), "")
	assert_eq(gear.items.size(), 3)
	assert_empty(restored.audit())


func test_forge_probability_mass_and_honor_doctrine_are_exact_and_bounded() -> void:
	var rules := _db.rules.captain_equipment
	var counts := Vector3i.ZERO
	for roll in 10000:
		counts[rules.forge_tier(roll, 0) - 1] += 1
	assert_eq(counts, Vector3i(6500, 3000, 500))
	var state := _morning()
	assert_eq(state.build(_db, "war_school"), "")
	var gear := state.captains.equipment
	assert_eq(gear.learn_honor(state, _db), "")
	assert_eq(gear.learn_honor(state, _db), "")
	assert_false(gear.learn_honor(state, _db).is_empty())
	assert_eq(rules.forge_odds(gear.honor_rank), Vector3i(6250, 3200, 550))
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(loaded != null)
	if loaded != null:
		assert_eq(loaded.captains.equipment.honor_rank, 2)
		assert_empty(loaded.audit())


func test_ring_instances_can_move_while_wounded_and_cannot_bypass_capped_slots() -> void:
	var state := _morning()
	_add_officer(state, 1)
	_add_officer(state, 2)
	var gear := state.captains.equipment
	for _i in 3:
		gear._receive(&"ring_bastion_signet")
	state.captains.injure_from_receipt(1, state.day, _db.rules.player_captains)
	assert_true(state.captains.owned[1].resting(state.day))
	assert_eq(gear.equip(state, _db, 1, &"ring_1", 1), "")
	assert_eq(gear.equip(state, _db, 1, &"ring_2", 2), "")
	assert_eq(gear.equip(state, _db, 1, &"ring_3", 3), "")
	assert_false(gear.equip(state, _db, 2, &"ring_1", 1).is_empty())
	assert_false(gear.equip(state, _db, 2, &"weapon", 1).is_empty())
	var effects := PlayerCaptainEquipment.bonuses(gear.loadout(1), _db, &"foot")
	assert_eq(effects[&"officer_armor"], 3)
	assert_eq(effects[&"officer_hp_percent"], 12)
	assert_eq(gear.equip(state, _db, 1, &"ring_1", 0), "")
	assert_eq(gear.equip(state, _db, 2, &"ring_1", 1), "")
	var restored := CampaignCodec.decode(CampaignCodec.encode(state), _db)
	assert_true(restored != null)
	if restored != null:
		var saved := restored.captains.equipment
		assert_eq(saved.equipped(2, &"ring_1").serial, 1)
		assert_eq(saved.equipped(1, &"ring_2").serial, 2)
		assert_eq(saved.items.size(), 3)


func test_campaign_route_carries_equipment_but_starts_a_new_market_day() -> void:
	var story := StoryProfile.new()
	var state := story.prepare(_db, "raven_keep")
	_add_officer(state, 1)
	var equipment := state.captains.equipment
	equipment._receive(&"ring_bastion_signet")
	assert_eq(equipment.equip(state, _db, 1, &"ring_1", 1), "")
	equipment.forge_day = PlayerCaptainEquipment.day_key(state)
	equipment.crafted = 2
	state.phase = CampaignState.Phase.VICTORY
	assert_true(story.record_victory(_db))
	var next := story.prepare(_db, "ridge_pass")
	assert_true(next != null and next.story_assault)
	if next == null:
		return
	assert_eq(next.captains.equipment.equipped(1, &"ring_1").kind, &"ring_bastion_signet")
	assert_eq(next.captains.equipment.attempts_used(next), 0)
	assert_empty(next.captains.equipment.offers(next, _db))


func test_only_the_assigned_matching_company_gets_gear_and_ids_cannot_repeat() -> void:
	var rows: Array[Array] = [[1, "pendant_forge_medallion", "pendant"]]
	var used: Dictionary = {}
	assert_true(PlayerCaptainEquipment.valid_loadout(rows, _db, used))
	assert_false(PlayerCaptainEquipment.valid_loadout(rows, _db, used))
	var crew := PlayerCaptainEquipment.bonuses(rows, _db, &"engine")
	var cavalry := PlayerCaptainEquipment.bonuses(rows, _db, &"mounted")
	var unassigned := PlayerCaptainEquipment.bonuses(rows, _db, &"")
	assert_eq(crew[&"company_damage_percent"], 3)
	assert_false(cavalry.has(&"company_damage_percent"))
	assert_false(unassigned.has(&"company_damage_percent"))
	assert_eq(cavalry[&"officer_attack_percent"], 1)
	assert_eq(unassigned[&"officer_attack_percent"], 1)


## Army bonuses (0.41.0) count the officers who lead a squad, add up and stop at the ceiling.
func test_gear_of_leading_officers_lifts_an_arm_of_the_army_up_to_the_ceiling() -> void:
	var state := _morning()
	var gear := state.captains.equipment
	for id: int in [1, 2]:
		_add_officer(state, id)
		for _i in 3:
			gear._receive(&"ring_bastion_signet")
	for serial in range(1, 7):
		var slot := PlayerCaptainEquipment.SLOTS[2 + (serial - 1) % 3]
		assert_eq(gear.equip(state, _db, 1 if serial <= 3 else 2, slot, serial), "")
	state.captains.owned[1].squad_id = 0
	assert_true(ArmyGear.of_state(state, _db).is_empty(), "captains without squads bring nothing")
	state.captains.owned[1].squad_id = 1
	var key := &"army_mounted_move_percent"
	var limit := _db.rules.captain_equipment.army_move_percent
	assert_eq(ArmyGear.of_state(state, _db)[key], mini(12, limit))
	state.captains.owned[2].squad_id = 2
	assert_eq(ArmyGear.of_state(state, _db)[key], limit)


func test_army_gear_changes_only_its_own_arm_and_never_heroes() -> void:
	var gear: Dictionary[StringName, int] = {
		&"army_foot_attack_percent": 10,
		&"army_foot_armor": 1,
		&"army_foot_move_percent": 10,
		&"army_foot_health_percent": 10
	}
	var plain := _db.get_unit(&"swordsman")
	var better := plain.scaled(100, 100, 100, 100)
	ArmyGear.apply(better, gear)
	assert_eq(better.damage, roundi(plain.damage * 1.1))
	assert_eq(better.max_hp, roundi(plain.max_hp * 1.1))
	assert_eq(better.armor, plain.armor + 1)
	assert_near(better.speed, plain.speed * 1.1, 0.001)
	for other: StringName in [&"archer", &"captain"]:
		var def := _db.get_unit(other).scaled(100, 100, 100, 100)
		ArmyGear.apply(def, gear)
		assert_eq(def.damage, _db.get_unit(other).damage, str(other))
		assert_eq(def.max_hp, _db.get_unit(other).max_hp, str(other))


static func _add_officer(state: CampaignState, id: int) -> void:
	var officer := PlayerCaptain.new()
	officer.id = id
	officer.kind = &"last_line"
	officer.origin_rank = 5
	officer.squad_id = 1 if id == 1 else 0
	state.captains.owned[id] = officer
	state.captains.next_id = id + 1
