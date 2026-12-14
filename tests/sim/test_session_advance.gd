extends TestCase
## Ordered assaults into the courtyard: hold an open gate, contest the
## route or batter the closed gate. The reference supplies no per-tick state.
const C = SiegeSession.Command
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")


func _battle(guards: Vector2, open: bool, count: int) -> void:
	var db := GameDB.load_default(20)
	var roster := [[&"militia", 0, guards, 1], [&"swordsman", 1, Vector2(1430, 320), count]]
	var w := SimWorld.new(db, 182, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.army_balance = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 2900
	var owner := SiegeSession.start(db, 182, 203, roster, 2900, true)
	assert_true(owner != null)
	if owner == null:
		return
	for row: Array in roster:
		var s := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int
		)
		s.stance = SimSquad.Stance.HOLD_GROUND
	var rec := Recorder.new()
	var gate := w.siege.fortress.gate_index
	var destination := Vector2(w.siege.keep.point.x, 320)
	while w.siege.winner < 0 and w.tick < 2900:
		var cmd := PackedInt64Array()
		if open and w.tick == 0:
			assert_true(
				w.queue_command(SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, gate))
			)
			cmd = PackedInt64Array([C.OPEN, gate])
		if w.tick == 1:
			assert_true(
				w.queue_command(AttackMoveCommand.create(2, PackedInt32Array([2]), destination))
			)
			cmd = PackedInt64Array([C.ATTACK_MOVE, 2, int(destination.x), 320])
		if not owner.step(cmd):
			assert_true(false, "rejected %s t%d keep %s" % [guards, w.tick + 1, destination])
			return
		w.step()
		var expected := rec.capture(w, 203)
		var got := owner.snapshot()
		if got != expected:
			for n in mini(got.size(), expected.size()):
				if got[n] != expected[n]:
					assert_true(
						false,
						(
							"advance %s/%s/%d t%d [%d] %s != %s"
							% [guards, open, count, w.tick, n, expected[n], got[n]]
						)
					)
					return
			assert_eq(got.size(), expected.size())
			return
	assert_true(w.siege.winner >= 0)
	if guards.y == 320:
		assert_eq(w.units.size(), count)
		assert_eq(w.siege.winner, 1)
	elif open:
		# The reference's WallAssault currently checks HP and capture, not
		# gate openness. Never infer entry from the anchor alone.
		var crossed := w.units[-1].pos.x < w.siege.fortress.x
		assert_eq(crossed, count > 1)
		assert_true(w.squads[-1].anchor.x < w.siege.fortress.x)
		assert_true(w.siege.fortress.segments[gate].hp < w.siege.fortress.segments[gate].max_hp)
	else:
		assert_true(w.siege.fortress.segments[gate].hp < w.siege.fortress.segments[gate].max_hp)


func test_active_order_reaches_and_contests_keep() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_battle(Vector2(320, 65), true, 1)
	_battle(Vector2(320, 65), true, 6)
	_battle(Vector2(670, 320), true, 6)
	_battle(Vector2(1320, 320), true, 6)
	_battle(Vector2(320, 65), false, 6)


func test_post_volley_applies_one_shock() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var roster := [[&"archer", 0, Vector2(1570, 320), 6], [&"swordsman", 1, Vector2(1810, 320), 6]]
	var w := SimWorld.new(db, 182, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.army_balance = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 300
	w.morale = BattleMorale.new()
	var owner := SiegeSession.start(db, 182, 203, roster, 300, true, {"morale": true})
	assert_true(owner != null)
	if owner == null:
		return
	for row: Array in roster:
		var s := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int
		)
		s.stance = SimSquad.Stance.HOLD_GROUND
	var rec := Recorder.new()
	var volley := false
	var ids := PackedInt32Array([1])
	assert_true(w.queue_command(SetFireModeCommand.create(1, ids, SimSquad.FireMode.VOLLEY)))
	for n in 100:
		assert_true(owner.step(PackedInt64Array([C.VOLLEY, 1]) if n == 0 else PackedInt64Array()))
		w.step()
		if rec.capture(w, 203) != owner.snapshot():
			fail("volley shock t%d" % w.tick)
			return
		if not volley and w.get_squad(2).shock > 0:
			assert_eq(w.get_squad(2).shock, db.rules.combat.volley_shock)
			volley = true
		if w.siege.winner >= 0:
			break
	assert_true(volley)
