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
	var w := SimWorld.new(db, 149, BattleSetup.FIELD)
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	w.attacker_controlled = true
	w.army_balance = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 500
	var assault := StoryAssault.new()
	assault.field_camp = StoryFieldCamp.new(db, true)
	assault.garrison_response = StoryGarrisonResponse.new()
	assault.director = ExpeditionDirector.new(ExpeditionDirector.Plan.LINE, 0)
	assault.vigor = -1
	assault.room = works.expedition.room
	assault.starting_gold = works.expedition.gold
	for kind in TYPES:
		assault.offers[kind] = db.get_unit(kind).cost_gold
	w.assault_player = assault
	if works.get("morale", false):
		w.morale = BattleMorale.new()
	for m: Array in works.get("machines", []):
		w.siege.add_machine(m[1] as StringName, m[0] as int, m[2] as Vector2)
	for row: Array in rows:
		var s := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int
		)
		s.stance = SimSquad.Stance.HOLD_GROUND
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
	var owner := SiegeSession.start(db, 149, GEN, rows, 500, true, works)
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
