extends TestCase
## Compare mounted combat and gate commands every tick with unmodified SimWorld.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const C = SiegeSession.Command
const GEN := 1409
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
	assault.room = 3
	assault.starting_gold = 2500
	for kind in TYPES:
		assault.offers[kind] = db.get_unit(kind).cost_gold
	if works.has("expedition"):
		w.assault_player = assault
	if works.has("powder"):
		w.supplies = BattleSupplies.new({"powder": works.powder}, db.rules.economy)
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


func _case(
	rows: Array, actions: Dictionary, ticks: int, campaign: bool = false, stock: int = -1
) -> Dictionary:
	var db := GameDB.load_default(20)
	if campaign and ticks > 200:
		db.siege.rules["wall_hp"] = 100.0
	var works := _config() if campaign else {}
	works["morale"] = true
	if stock >= 0:
		works["powder"] = stock
	var w := _reference(db, rows, works)
	var owner := SiegeSession.start(db, 149, GEN, rows, 500, true, works)
	var out := {
		"charge": 0,
		"brace": 0,
		"fire": 0,
		"wall": 0,
		"retreat": 0,
		"ticks": 0,
		"crossed": 0,
		"ended": false,
		"watch": 0,
		"spent": 0,
		"clock": 0,
		"kills": 0
	}
	if owner == null:
		fail("refused start")
		return out
	var rec := Recorder.new()
	var before := w.siege.fortress.segments[1].hp
	if not _same(w, owner, rec):
		return out
	while w.tick < ticks and w.siege.winner < 0:
		var t := w.tick + 1
		var cmd := PackedInt64Array(actions.get(t, []) as Array)
		if not cmd.is_empty():
			if cmd[0] == C.ATTACK_MOVE and cmd[2] < 0:
				cmd[2] = int(w.siege.keep.point.x)
			var ids := PackedInt32Array([cmd[1]])
			match cmd[0]:
				C.ATTACK:
					assert_true(w.queue_command(AttackCommand.create(t, ids, cmd[2])))
				C.MOVE:
					assert_true(
						w.queue_command(MoveCommand.create(t, ids, Vector2(cmd[2], cmd[3])))
					)
				C.ATTACK_MOVE:
					assert_true(
						w.queue_command(AttackMoveCommand.create(t, ids, Vector2(cmd[2], cmd[3])))
					)
				C.OPEN:
					assert_true(
						w.queue_command(
							SiegeCommand.create(t, SiegeCommand.Action.OPEN_GATE, cmd[1])
						)
					)
		if not owner.step(cmd):
			fail("refused at %d" % t)
			return out
		w.step()
		if not _same(w, owner, rec):
			return out
		for e in w.events:
			match e.type:
				SimEvent.Type.CHARGE:
					out.charge += 1
				SimEvent.Type.BRACED:
					out.brace += 1
				SimEvent.Type.FIRE:
					out.fire += 1
		for squad in w.squads:
			if squad.recharge_until > w.tick:
				out.retreat += 1
			if squad.mode == SimSquad.Mode.BRACE:
				out.watch += 1
		out.ended = w.get_squad(2) != null and w.get_squad(2).order == SimSquad.Order.NONE
		out.wall = before - w.siege.fortress.segments[1].hp
		if w.supplies != null:
			out.spent = w.supplies.powder_spent
			out.kills = w.supplies.kills
			out.clock = w.get_unit(1).cooldown_ticks if w.get_unit(1) != null else -1
		out.ticks = t
		if w.get_unit(2) != null:
			out.crossed = int(w.get_unit(2).pos.x < 1100)
	return out


func test_charging_into_pikes() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"pikeman", 0, Vector2(1440, 290), 1], [&"gendarme", 1, Vector2(1680, 290), 1]]
	var result := _case(rows, {1: [C.ATTACK, 2, 1, 0]}, 85)
	assert_true((result.watch as int) > 0)
	assert_true((result.brace as int) > 0)
	assert_eq(result.charge as int, 0)


func test_recovery_and_second_charge() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [
		[&"faith_sword", 0, Vector2(1440, 290), 1], [&"winged_hussar", 1, Vector2(1680, 290), 1]
	]
	var result := _case(rows, {1: [C.ATTACK, 2, 1, 0]}, 280)
	assert_eq(result.charge, 2)
	assert_eq(result.retreat, 50)


func test_mounted_ranged_intervals() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for kind: StringName in [&"dragoon", &"reiter"]:
		var rows := [[&"archer", 0, Vector2(1440, 290), 1], [kind, 1, Vector2(1630, 290), 1]]
		var result := _case(rows, {}, 68)
		assert_true((result.fire as int) >= 2)


func test_idle_riders_never_damage_wall() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"militia", 0, Vector2(440, 520), 1], [&"scout_rider", 1, Vector2(1175, 160), 1]]
	var result := _case(rows, {}, 60)
	assert_eq(result.wall as int, 0)
	assert_eq(result.ticks as int, 60)


func test_wall_order_uses_weak_hits() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for op: int in [C.MOVE, C.ATTACK_MOVE]:
		var rows := [
			[&"militia", 0, Vector2(440, 520), 1], [&"scout_rider", 1, Vector2(1270, 160), 1]
		]
		var result := _case(rows, {1: [op, 2, 1100, 160]}, 65, true)
		assert_eq(result.wall, 4)


func test_open_passage_is_a_move_not_an_assault() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"militia", 0, Vector2(440, 520), 1], [&"gendarme", 1, Vector2(1430, 320), 1]]
	var result := _case(rows, {1: [C.OPEN, 2], 2: [C.ATTACK_MOVE, 2, -1, 320]}, 214)
	assert_eq(result.crossed, 1)


func test_mounted_gunners_consume_available_stock_only() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"dragoon", 0, Vector2(1440, 290), 1], [&"greatsword", 1, Vector2(1630, 290), 1]]
	for stock: int in [0, 1, 2]:
		var result := _case(rows, {}, 80, false, stock)
		assert_eq(result.spent, stock)
		assert_eq(result.fire, stock)
		assert_eq(result.clock, 57)


func test_whole_companies_and_defensive_pikes() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"guard_pike", 0, Vector2(1440, 290), 5], [&"gendarme", 1, Vector2(1680, 290), 4]]
	var result := _case(rows, {1: [C.ATTACK, 2, 1, 0]}, 131)
	assert_eq(result.brace, 4)
	var campaign := [
		[&"militia", 0, Vector2(440, 520), 1], [&"scout_rider", 1, Vector2(1270, 192), 8]
	]
	result = _case(campaign, {1: [C.MOVE, 2, 1100, 192]}, 65, true)
	assert_eq(result.wall, 24)


func test_bounty_and_conservation_when_shooter_is_in_the_expedition() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := [[&"fire_mage", 0, Vector2(1440, 290), 1], [&"reiter", 1, Vector2(1630, 290), 3]]
	var result := _case(rows, {}, 65, true, 4)
	assert_eq(result.spent, 3)
	assert_eq(result.kills, 1)


func test_breach_finishes_explicit_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# 100 HP is the catalog minimum; the riders must stop striking on breach.
	var rows := [[&"militia", 0, Vector2(440, 520), 1], [&"gendarme", 1, Vector2(1270, 192), 4]]
	var result := _case(rows, {1: [C.MOVE, 2, 1100, 192]}, 250, true)
	assert_eq(result.wall, 100)
	assert_true(result.ended as bool)
