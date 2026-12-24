extends TestCase
## Use real StoryAssault and queue_command. No target, spawn point, response
## time or reference decision is passed to C++.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const C = SiegeSession.Command
const GEN := 1408
const TYPES: Array[StringName] = [&"militia", &"archer", &"swordsman"]


func _config(gold: int = 2500, room: int = 3) -> Dictionary:
	return {"expedition": {"gold": gold, "room": room, "offers": TYPES}}


func _reference(db: GameDB, rows: Array, works: Dictionary) -> SimWorld:
	var w := SimWorld.new(
		db, 149, db.siege.march_field() if works.get("ring", false) else BattleSetup.FIELD
	)
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	w.attacker_controlled = true
	w.army_balance = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 1500
	var assault := StoryAssault.new()
	assault.field_camp = StoryFieldCamp.new(db, true)
	assault.garrison_response = StoryGarrisonResponse.new()
	assault.director = ExpeditionDirector.new(ExpeditionDirector.Plan.LINE, 0)
	var cfg: Dictionary = works.expedition
	if cfg.has("patrols"):
		assault.director = ExpeditionDirector.new(
			cfg.get("policy", ExpeditionDirector.Plan.RAID) as int, 0
		)
		assault.director.patrols.assign(cfg.patrols as Array)
	assault.vigor = -1
	assault.defender_powder = cfg.get("defender_powder", 0) as int
	for battery: Array in works.get("towers", []):
		w.siege.build_tower(battery[0] as int, battery[1] as StringName)
	for hazard: Array in works.get("traps", []):
		w.siege.build_trap(hazard[0] as int, hazard[1] as StringName)
	assault.room = works.expedition.room
	assault.starting_gold = works.expedition.gold
	for kind in TYPES:
		assault.offers[kind] = db.get_unit(kind).cost_gold
	for kind in SiegeSession.ENGINES:
		assault.engine_offers[kind] = db.rules.director.engine_cost.get(String(kind), 0)
	w.assault_player = assault
	if works.has("powder"):
		w.supplies = BattleSupplies.new({"powder": works.powder}, db.rules.economy)
	if works.get("morale", false):
		w.morale = BattleMorale.new()
	for m: Array in works.get("machines", []):
		w.siege.add_machine(m[1] as StringName, m[0] as int, m[2] as Vector2)
	if cfg.has("inherited"):
		ExpeditionFront.restore_camp(w, cfg.inherited as Dictionary)
	for row: Array in rows:
		var s := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int
		)
		s.stance = SimSquad.Stance.HOLD_GROUND
		if s.id in assault.director.patrols:
			s.stance = SimSquad.Stance.AGGRESSIVE
	for row: Array in works.get("garrison", []):
		var garrison := w.get_squad(row[0] as int)
		assert_true(w.siege.mount(w, garrison, w.siege.fortress.segment(row[1] as int)))
	for injury: Array in works.get("wounds", []):
		w.get_unit(injury[0] as int).hp = injury[1] as int
	return w


func _same(w: SimWorld, owner: SiegeSession, rec: RefCounted) -> bool:
	var a: PackedInt64Array = rec.call(&"capture", w, GEN)
	var b := owner.snapshot()
	if a == b:
		return true
	for j in mini(a.size(), b.size()):
		if a[j] != b[j]:
			fail("expedition t%d at %d: reference=%d native=%d" % [w.tick, j, a[j], b[j]])
			return false
	fail("expedition t%d: sizes %s/%s" % [w.tick, a.size(), b.size()])
	return false


func _trial(rows: Array, works: Dictionary, actions: Dictionary, ticks: int) -> SimWorld:
	var db := GameDB.load_default(20)
	var w := _reference(db, rows, works)
	var owner := SiegeSession.start(db, 149, GEN, rows, 1500, true, works)
	var recorder := Recorder.new()
	if owner == null:
		fail("expedition start")
		return w
	if not _same(w, owner, recorder):
		return w
	while w.tick < ticks and w.siege.winner < 0:
		var t := w.tick + 1
		var command := PackedInt64Array(actions.get(t, []) as Array)
		if not command.is_empty():
			var id := command[1]
			var input: AssaultPlayerCommand
			match command[0]:
				C.HIRE:
					input = AssaultPlayerCommand.hire(t, TYPES[id])
				C.BUILD_CAMP:
					input = AssaultPlayerCommand.build_camp(
						t, StoryFieldCamp.BUILDINGS[id], Vector2(command[2], command[3])
					)
				C.BUY_ENGINE:
					input = AssaultPlayerCommand.hire_engine(t, SiegeSession.ENGINES[id])
				C.ADVANCE_ENGINE:
					input = AssaultPlayerCommand.order_engine(t, id, command[2])
				C.HOLD_ENGINE:
					input = AssaultPlayerCommand.hold_engine(t, id)
			assert_true(w.queue_command(input))
		if not owner.step(command):
			fail("refused step %d %s" % [t, command])
			return w
		w.step()
		if not _same(w, owner, recorder):
			break
	return w


func test_hire_during_assault_and_consume_only_actual_spawn() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var troops: Array = [
		[&"swordsman", 0, Vector2(625, 160), 2], [&"archer", 1, Vector2(1480, 300), 2]
	]
	for morale: bool in [false, true]:
		var setup := _config()
		setup.morale = morale
		var w := _trial(troops, setup, {1: [C.HIRE, 0], 7: [C.HIRE, 1], 10: [C.HIRE, 2]}, 96)
		assert_true(w.assault_player.hired.size() >= 2)
		assert_true(w.assault_player.spent > 0)


func test_courtyard_reserves_intercept_a_real_intruder() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var troops: Array = [
		[&"militia", 0, Vector2(375, 180), 4],
		[&"militia", 0, Vector2(375, 460), 4],
		[&"swordsman", 1, Vector2(640, 320), 6]
	]
	var w := _trial(troops, _config(), {}, 200)
	var engaged := false
	for defender in w.squads:
		if defender.team == 0 and defender.anchor.x > 375:
			engaged = true
	assert_true(engaged)


func test_park_retarget_and_stop_expedition_machines() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var setup := _config()
	setup.machines = [[1, &"ram", Vector2(1650, 200)]]
	var troops: Array = [
		[&"militia", 0, Vector2(520, 120), 2], [&"militia", 1, Vector2(2010, 410), 2]
	]
	var actions: Dictionary = {
		8: [C.ADVANCE_ENGINE, 1, 1, 0], 20: [C.HOLD_ENGINE, 1], 44: [C.ADVANCE_ENGINE, 1, 2, 0]
	}
	var w := _trial(troops, setup, actions, 270)
	assert_eq(w.siege.machines[0].target_section, 2)
	assert_true(w.siege.machines[0].moved_at >= 44)


func test_refuse_unknown_orders_without_charging_or_consuming_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var rows: Array = [[&"militia", 0, Vector2(550, 130), 2], [&"archer", 1, Vector2(2050, 220), 1]]
	var invalid := _config()
	invalid.expedition.offers = [&"absent"]
	assert_true(SiegeSession.start(db, 149, GEN, rows, 500, true, invalid) == null)
	var owner := SiegeSession.start(db, 149, GEN, rows, 500, true, _config(8, 1))
	assert_true(owner != null)
	if owner == null:
		return
	var snapshot := owner.snapshot()
	for orders: Array in [
		[C.HIRE, -1],
		[C.HIRE, 0],
		[C.HIRE, 1, C.HIRE, 2],
		[C.HIRE, 5],
		[C.ADVANCE_ENGINE, 1, 1, 0],
		[C.HOLD_ENGINE, 1],
		[C.HOLD_FIRE, 1],
		[C.OPEN, 2]
	]:
		assert_false(owner.step(PackedInt64Array(orders)))
		assert_true(snapshot == owner.snapshot())
	assert_true(owner.step())


func test_room_and_gold_are_independent_limits_after_a_paid_spawn() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var rows: Array = [[&"militia", 0, Vector2(550, 130), 2], [&"archer", 1, Vector2(2050, 220), 1]]
	var price := db.get_unit(&"militia").cost_gold
	var hire := PackedInt64Array([C.HIRE, 0])
	for config: Dictionary in [_config(price, 3), _config(price * 3, 1)]:
		var owner := SiegeSession.start(db, 149, GEN, rows, 500, true, config)
		if owner == null:
			fail("expedition unavailable")
			return
		assert_true(owner.step(hire))
		var paid := owner.snapshot()
		assert_false(owner.step(hire))
		assert_true(owner.snapshot() == paid)
		assert_true(owner.step())


func test_buy_parked_machines_and_issue_real_orders_to_new_ids() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [[&"militia", 0, Vector2(550, 130), 2], [&"archer", 1, Vector2(2050, 220), 1]]
	var actions: Dictionary = {
		1: [C.BUY_ENGINE, 0],
		2: [C.BUY_ENGINE, 1],
		3: [C.BUY_ENGINE, 2],
		6: [C.ADVANCE_ENGINE, 2, 1, 0],
		9: [C.ADVANCE_ENGINE, 3, 1, 0],
		20: [C.HOLD_ENGINE, 3],
		25: [C.ADVANCE_ENGINE, 1, 2, 0]
	}
	var w := _trial(rows, _config(30000), actions, 290)
	assert_eq(w.assault_player.engine_purchases, 3)
	assert_eq(w.siege.machines.size(), 3)
	assert_true(w.assault_player.spent > 0)
	assert_eq(w.siege.machines[0].target_section, 2)
	assert_false(w.siege.machines[2].player_ordered)


func test_buy_engine_respects_active_slots_and_treasury_before_step() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var rows: Array = [[&"militia", 0, Vector2(550, 130), 2], [&"archer", 1, Vector2(2050, 220), 1]]
	var rich := _config(30000)
	rich.machines = []
	for i in 4:
		(rich.machines as Array).append([2, &"ram", Vector2(1600, 60 + i * 105)])
	for config: Dictionary in [rich, _config(1)]:
		var owner := SiegeSession.start(db, 149, GEN, rows, 500, true, config)
		if owner == null:
			fail("expedition unavailable")
			return
		var before := owner.snapshot()
		for i in SiegeSession.ENGINES.size():
			assert_false(owner.step(PackedInt64Array([C.BUY_ENGINE, i])))
			assert_true(owner.snapshot() == before)
		assert_true(owner.step())


func test_sortie_targets_nearest_machine_and_reassigns_after_kill() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [
		[&"swordsman", 0, Vector2(1650, 275), 8], [&"archer", 1, Vector2(2650, 210), 1]
	]
	var config := _config()
	var cfg: Dictionary = config.expedition
	cfg.patrols = [1]
	config.machines = [[2, &"ram", Vector2(1800, 275)], [2, &"ram", Vector2(1730, 275)]]
	var w := _trial(rows, config, {}, 2300)
	assert_true(w.siege.machines[1].hp == 0)
	assert_true(w.siege.machines[0].hp < w.siege.machines[0].max_hp)


func test_camp_supports_resupply_wounded_and_reinforcements() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [[&"militia", 0, Vector2(540, 330), 1], [&"archer", 1, Vector2(2540, 260), 1]]
	var works := _config(30000)
	works.powder = 0
	works.morale = true
	works.wounds = [[2, 20]]
	var actions := {
		1: [C.BUILD_CAMP, 3, 2640, 254],
		2: [C.BUILD_CAMP, 1, 2430, 254],
		3: [C.BUILD_CAMP, 2, 2430, 400],
		4: [C.BUILD_CAMP, 0, 2760, 350],
		6: [C.HIRE, 0]
	}
	var w := _trial(rows, works, actions, 91)
	assert_true(w.supplies.powder > 0)
	assert_true(w.get_unit(2).hp > 20)
	assert_eq(w.assault_player.field_camp.entries.size(), 4)
	assert_eq(w.assault_player.hired.size(), 1)


func test_three_director_policies_prefer_their_building_over_the_closest_engine() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [
		[&"swordsman", 0, Vector2(2160, 335), 8], [&"militia", 1, Vector2(2970, 126), 1]
	]
	for policy in range(ExpeditionDirector.Plan.RAID, ExpeditionDirector.COUNT):
		var works := _config(30000)
		var config: Dictionary = works.expedition
		config.patrols = [1]
		config.policy = policy
		works.powder = 0
		works.machines = [[2, &"ram", Vector2(2250, 330)]]
		var actions := {
			1: [C.BUILD_CAMP, 2, 2370, 230],
			2: [C.BUILD_CAMP, 3, 2490, 336],
			3: [C.BUILD_CAMP, 0, 2370, 412]
		}
		var w := _trial(rows, works, actions, 420)
		var name := ExpeditionDirector.TARGETS[policy - ExpeditionDirector.Plan.RAID]
		var work: SiegeMachine = w.assault_player.field_camp.entries.get(name)
		if work == null:
			fail("absent building")
			return
		assert_true(work.hp < work.max_hp)
		assert_eq(w.siege.machines[0].hp, w.siege.machines[0].max_hp)


func test_reject_blocked_sites_wrong_cost_and_existing_buildings() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [[&"militia", 0, Vector2(540, 330), 1], [&"archer", 1, Vector2(2540, 260), 1]]
	var owner := SiegeSession.start(
		GameDB.load_default(20), 149, GEN, rows, 500, true, _config(30000)
	)
	if owner == null:
		fail("start")
		return
	assert_true(owner.step(PackedInt64Array([C.BUILD_CAMP, 0, 2390, 400])))
	var old := owner.snapshot()
	for cmd: Array in [
		[C.BUILD_CAMP, 1, 2540, 260],
		[C.BUILD_CAMP, 2, 2400, 390],
		[C.BUILD_CAMP, 0, 2730, 345],
		[C.BUILD_CAMP, 1, 1200, 250],
		[C.HOLD_ENGINE, 1],
		[C.BUILD_CAMP, -1, 2670, 300]
	]:
		assert_false(owner.step(PackedInt64Array(cmd)))
		assert_true(owner.snapshot() == old)


func test_supplied_expedition_ends_instead_of_entering_night() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [[&"militia", 0, Vector2(540, 330), 1], [&"archer", 1, Vector2(2540, 260), 1]]
	var config := _config(30000)
	config.powder = 0
	var w := _trial(rows, config, {1: [C.BUILD_CAMP, 3, 2680, 254]}, 1505)
	assert_eq(w.tick, 1500)
	assert_eq(w.siege.winner, 0)
	assert_eq(w.siege.phase, SiegeBattle.Phase.FINISHED)


func test_inherited_workshop_keeps_damage_and_does_not_charge_twice() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [
		[&"swordsman", 0, Vector2(2110, 325), 8], [&"militia", 1, Vector2(2970, 126), 1]
	]
	var works := _config(30000)
	var config: Dictionary = works.expedition
	config.patrols = [1]
	config.inherited = {"camp": {"workshop": [2350.0, 320.0]}, "camp_hp": {"workshop": 2}}
	works.machines = [[2, &"ram", Vector2(2250, 330)]]
	var w := _trial(rows, works, {}, 740)
	assert_eq(w.assault_player.spent, 0)
	assert_eq(w.siege.machines[1].hp, 0)
	assert_true(w.siege.machines[0].hp < w.siege.machines[0].max_hp)


func test_campaign_sized_field_two_gate_ring_and_authored_engine_kit() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows: Array = [
		[&"swordsman", 0, Vector2(963, 800), 8],
		[&"crossbowman", 0, Vector2(850, 480), 6],
		[&"militia", 1, Vector2(3010, 620), 7]
	]
	var config := _config()
	config.ring = true
	config.garrison = [[2, 7]]
	config.morale = true
	config.powder = 235
	config.machines = [
		[9, &"ram", Vector2(2292, 548)],
		[9, &"ladder", Vector2(2292, 753)],
		[9, &"bombard", Vector2(2397, 378)],
		[9, &"catapult", Vector2(2397, 923)]
	]
	var actions := {1: [C.ADVANCE_ENGINE, 1, 9, 0], 2: [C.ADVANCE_ENGINE, 3, 9, 0], 3: [C.HIRE, 1]}
	var w := _trial(rows, config, actions, 405)
	assert_eq(w.siege.fortress.gates.size(), 2)
	assert_true(w.siege.machines[0].pos.x < 2292)


func _field_works(tower: StringName, trap: StringName, stock: int = 90) -> Dictionary:
	var setup := _config(10000)
	setup.expedition.defender_powder = stock
	setup.towers = [[1, tower]]
	setup.traps = [[1, trap]]
	setup.machines = [[1, &"ram", Vector2(1275, 192)], [1, &"bombard", Vector2(1710, 192)]]
	setup.powder = 43
	return setup


func _column() -> Array:
	return [
		[&"militia", 0, Vector2(500, 460), 2],
		[&"archer", 1, Vector2(1230, 192), 5],
		[&"swordsman", 1, Vector2(1560, 290), 3]
	]


func test_active_fortress_and_player_column_share_one_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var setup := _field_works(&"cannon", &"tar_pit")
	var actions := {
		1: [C.ADVANCE_ENGINE, 1, 1, 0],
		2: [C.ADVANCE_ENGINE, 2, 1, 0],
		3: [C.HIRE, 0],
		4: [C.BUILD_CAMP, 0, 2760, 350]
	}
	var w := _trial(_column(), setup, actions, 210)
	assert_eq(w.tick, 210)
	assert_eq(w.assault_player.hired.size(), 1)
	assert_eq(w.assault_player.field_camp.entries.size(), 1)
	assert_true(w.assault_player.defender_powder < 90)
	assert_eq(w.supplies.powder, 43)
	assert_true(w.siege.traps[1].ready_at > 0)
	assert_true(w.siege.machines[0].slow_until > 0)
	assert_true(w.siege.machines[1].shots > 0)
	var gun := w.siege.tower_on(1)
	assert_true(gun.hp < gun.max_hp(w.siege.catalog))
	assert_true(gun.ready_at > 0)


func test_held_engine_remains_a_target_and_empty_defender_stock_stays_empty() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _trial(_column(), _field_works(&"cannon", &"moat", 0), {}, 125)
	assert_eq(w.assault_player.defender_powder, 0)
	assert_eq(w.supplies.powder, 43)
	assert_eq(w.siege.tower_on(1).ready_at, 0)
	assert_eq(w.siege.machines[0].hp, w.siege.machines[0].max_hp)
	w = _trial(_column(), _field_works(&"cannon", &"moat", 90), {}, 125)
	assert_true(w.siege.machines[0].hp < w.siege.machines[0].max_hp)


func test_mine_and_guns_debit_reference_ledgers_independently() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# SiegeHazards._detonate still uses BattleSupplies. Do not silently
	# rebalance it while porting: the gun uses defender_powder instead.
	var w := _trial(_column(), _field_works(&"arquebus", &"mine"), {}, 35)
	assert_true(w.siege.traps[1].spent)
	assert_true(w.assault_player.defender_powder < 90)
	assert_eq(w.supplies.powder, 43 - w.db.rules.economy.powder_per_mine)


func test_active_batteries_cross_fire_and_debuffs() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var actions := {1: [C.ADVANCE_ENGINE, 1, 1, 0], 2: [C.ADVANCE_ENGINE, 2, 1, 0]}
	for tower: StringName in [
		&"arrow",
		&"crossbow",
		&"arquebus",
		&"cannon",
		&"mortar",
		&"ballista",
		&"catapult",
		&"tar",
		&"arcane",
		&"frost",
		&"flame",
		&"bombard",
		&"watch",
		&"healing",
		&"trapper"
	]:
		var setup := _field_works(tower, &"caltrops")
		setup.morale = true
		var w := _trial(_column(), setup, actions, 165)
		assert_eq(w.tick, 165, String(tower))


func test_invalid_stock_or_duplicate_trap_refuses_before_first_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var setup := _field_works(&"arrow", &"tar_pit")
	for stock: Variant in [-1, 1.25, 1000001, "0"]:
		setup.expedition.defender_powder = stock
		assert_true(SiegeSession.start(db, 149, GEN, _column(), 1500, true, setup) == null)
	setup.expedition.defender_powder = 40
	(setup.traps as Array).append([1, &"moat"])
	assert_true(SiegeSession.start(db, 149, GEN, _column(), 1500, true, setup) == null)


func test_hazards_and_retargeted_engine_with_a_funded_guard() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var actions := {
		1: [C.ADVANCE_ENGINE, 1, 1, 0],
		9: [C.HOLD_ENGINE, 1],
		10: [C.ADVANCE_ENGINE, 2, 1, 0],
		24: [C.ADVANCE_ENGINE, 1, 2, 0],
		33: [C.ADVANCE_ENGINE, 1, 1, 0]
	}
	for trap: StringName in [&"stakes", &"moat", &"tar_pit", &"ward_rune", &"mine", &"caltrops"]:
		var setup := _field_works(&"frost", trap)
		var w := _trial(_column(), setup, actions, 190)
		assert_eq(w.tick, 190, String(trap))
		assert_eq(w.siege.machines[0].target_section, 1)
