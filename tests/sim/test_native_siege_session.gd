extends TestCase
## Compare autonomous step -> immutable vectors against the real SimWorld.step;
## the native owner never sees the reference or any per-tick input except commands.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 201
const C = SiegeSession.Command


func _attack_orders(w: SimWorld, scenario: int) -> PackedInt64Array:
	if scenario == 540 and w.tick in [0, 65, 91]:
		var ids := PackedInt32Array([1])
		var mode := SimSquad.FireMode.HOLD_FIRE if w.tick == 65 else SimSquad.FireMode.VOLLEY
		assert_true(w.queue_command(SetFireModeCommand.create(w.tick + 1, ids, mode)))
		return PackedInt64Array([C.HOLD_FIRE if w.tick == 65 else C.VOLLEY, 1])
	if scenario >= 530 and scenario < 540:
		var ids := PackedInt32Array([2])
		if scenario == 533 and w.tick == 15:
			assert_true(w.queue_command(RetreatCommand.create(w.tick + 1, ids, Vector2(2100, 320))))
			return PackedInt64Array([C.RETREAT, 2, 2100, 320])
		if w.tick == 0:
			assert_true(w.queue_command(AttackMoveCommand.create(1, ids, Vector2(1450, 320))))
			return PackedInt64Array([C.ATTACK_MOVE, 2, 1450, 320])
	if scenario >= 520 and scenario < 530 and w.tick == 0:
		var id := 1 if scenario == 522 else 2
		assert_true(w.queue_command(AttackCommand.create(1, PackedInt32Array([id]), 3 - id)))
		return PackedInt64Array([C.ATTACK, id, 3 - id, 0])
	return PackedInt64Array()


func _orders(w: SimWorld, scenario: int) -> PackedInt64Array:
	var ops := PackedInt64Array()
	if scenario >= 520:
		return _attack_orders(w, scenario)
	if scenario >= 510 and scenario < 520:
		var points := [
			Vector2(1800, 320), Vector2(1550, 126), Vector2(1850, 337), Vector2(1490, 245)
		]
		if w.tick == 0 or (scenario == 513 and w.tick == 22):
			var point: Vector2 = points[0 if w.tick else scenario - 510]
			var id := 2 if scenario != 512 else 1
			assert_true(
				w.queue_command(MoveCommand.create(w.tick + 1, PackedInt32Array([id]), point))
			)
			return PackedInt64Array([C.MOVE, id, int(point.x), int(point.y)])
	if scenario in [10, 11] or (scenario >= 500 and scenario < 510):
		var gate_id := w.siege.fortress.gate_index
		if w.tick == 0 or (scenario < 500 and w.tick == 100):
			var opening := w.tick == 0
			var action := (
				SiegeCommand.Action.OPEN_GATE if opening else SiegeCommand.Action.CLOSE_GATE
			)
			assert_true(w.queue_command(SiegeCommand.create(w.tick + 1, action, gate_id)))
			return PackedInt64Array([C.OPEN if opening else C.CLOSE, gate_id])
		if w.tick == 1:
			var ids := PackedInt32Array([2])
			var destination := Vector2(w.siege.keep.point.x, 320)
			assert_true(w.queue_command(MoveCommand.create(w.tick + 1, ids, destination)))
			return PackedInt64Array([C.MARCH_KEEP, 2])
	if scenario != 3:
		return ops
	return _gate(w, ops)


func _gate(w: SimWorld, ops: PackedInt64Array) -> PackedInt64Array:
	var gate := w.siege.fortress.gate_index
	var controls := {0: C.OPEN, 12: C.LOWER, 35: C.RAISE, 81: C.CLOSE, 109: C.OPEN}
	var actions: Array[SiegeCommand.Action] = [
		SiegeCommand.Action.OPEN_GATE,
		SiegeCommand.Action.CLOSE_GATE,
		SiegeCommand.Action.RAISE_GRATE,
		SiegeCommand.Action.LOWER_GRATE
	]
	if controls.has(w.tick):
		var command: int = controls[w.tick]
		assert_true(w.queue_command(SiegeCommand.create(w.tick + 1, actions[command - 1], gate)))
		ops.append_array(PackedInt64Array([command, gate]))
	if w.tick in [1, 40]:
		var hold := w.tick == 1
		var mode := SimSquad.FireMode.HOLD_FIRE if hold else SimSquad.FireMode.AT_WILL
		assert_true(
			w.queue_command(SetFireModeCommand.create(w.tick + 1, PackedInt32Array([1]), mode))
		)
		ops.append_array(PackedInt64Array([C.HOLD_FIRE if hold else C.FREE_FIRE, 1]))
	return ops


func _difference(a: PackedInt64Array, b: PackedInt64Array) -> String:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return "index %d: reference=%d owner=%d" % [i, a[i], b[i]]
	return "size %d != %d" % [a.size(), b.size()]


func _battle(
	db: GameDB,
	seed_value: int,
	scenario: int,
	spawns: Array,
	duration: int,
	balanced: bool,
	works: Dictionary = {}
) -> int:
	var owner := SiegeSession.start(db, seed_value, GENERATION, spawns, duration, balanced, works)
	if owner == null:
		assert_true(false, "owner refused scenario %d" % scenario)
		return -1
	var w := SimWorld.new(db, seed_value, BattleSetup.FIELD)
	# Reference and candidate must not share the separation or targeting kernel.
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.army_balance = balanced
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = duration
	for tower: Array in works.get("towers", []):
		w.siege.build_tower(tower[0] as int, tower[1] as StringName)
	for m: Array in works.get("machines", []):
		w.siege.add_machine(m[1] as StringName, m[0] as int, m[2] as Vector2)
	for trap: Array in works.get("traps", []):
		w.siege.build_trap(trap[0] as int, trap[1] as StringName)
	for row: Array in spawns:
		var squad := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int if row.size() == 4 else 1
		)
		squad.stance = SimSquad.Stance.HOLD_GROUND
	var recorder := Recorder.new()
	var fired := false
	var moving := false
	var triggered := false
	var made_contact := false
	var biggest := 0
	while w.siege.winner == -1 and w.tick < duration:
		var commands := _orders(w, scenario)
		if not owner.step(commands):
			assert_true(false, "scenario %d tick %d refused" % [scenario, w.tick + 1])
			return -1
		w.step()
		if scenario >= 520 and scenario < 530:
			for e in w.events:
				if e.type == SimEvent.Type.HIT and e.source_team == (0 if scenario == 522 else 1):
					made_contact = true
		if scenario == 540:
			var fired_now := 0
			for e in w.events:
				if e.type == SimEvent.Type.FIRE and e.source_team == 0:
					fired_now += 1
			biggest = maxi(biggest, fired_now)
		for tower: SiegeTower in w.siege.towers.values():
			fired = fired or tower.ready_at > 0
		for m in w.siege.machines:
			moving = moving or m.moved_at > 0
		for t: SiegeTrap in w.siege.traps.values():
			triggered = triggered or t.ready_at > 0 or t.spent or t.hp < t.profile.hp
		var expected := recorder.capture(w, GENERATION)
		var actual := owner.snapshot()
		if expected != actual:
			assert_true(
				false,
				(
					"scenario %d seed %d tick %d: %s"
					% [scenario, seed_value, w.tick, _difference(expected, actual)]
				)
			)
			return -1
	assert_true(w.siege.winner != -1)
	if scenario >= 520 and scenario < 530:
		assert_true(made_contact, "no hits in scenario %d" % scenario)
	if scenario == 540:
		assert_true(biggest >= 2)
	if scenario in [402, 403]:
		assert_true(w.units.size() < 12, "no casualty to close ranks around")
	if scenario >= 100 and scenario <= 111:
		assert_true(fired, "tower did not fire %d" % scenario)
	if works.has("machines"):
		assert_true(moving, "inactive engine %d" % scenario)
	if scenario >= 300 and scenario <= 304:
		assert_true(triggered, "trap did not act %d" % scenario)
	if scenario == 7:
		assert_eq(w.siege.fortress.segments[w.siege.fortress.gate_index].hp, 0)
	if scenario in [12, 13]:
		assert_eq(w.siege.powder_hp, 0)
	if scenario == 10:
		assert_eq(w.siege.winner, 1)
		assert_eq(w.siege.keep.held_ticks, w.siege.keep.hold_ticks)
	if scenario in [8, 9]:
		assert_eq(w.siege.winner, 1)
		if scenario == 8:
			assert_eq(w.siege.keep.held_ticks, w.siege.keep.hold_ticks)
		else:
			assert_true(w.siege.keep.destroyed)
	var result_tick := w.tick
	while w.siege.phase == SiegeBattle.Phase.NIGHT:
		var input := PackedInt64Array()
		if w.tick - result_tick in [10, 70]:
			assert_true(
				w.queue_command(SiegeCommand.create(w.tick + 1, SiegeCommand.Action.NIGHT_REPAIR))
			)
			input = PackedInt64Array([C.TOGGLE_REPAIR, -1])
		if not owner.step(input):
			assert_true(false, "night rejected")
			return -1
		w.step()
		var expected := recorder.capture(w, GENERATION)
		var actual := owner.snapshot()
		if expected != actual:
			assert_true(
				false,
				"night scenario %d tick %d: %s" % [scenario, w.tick, _difference(expected, actual)]
			)
			return -1
	var result := owner.frame()
	assert_eq(result.get("winner"), w.siege.winner)
	assert_eq(result.get("tick"), w.tick)
	assert_eq(result.get("snapshot_hash"), hash(recorder.capture(w, GENERATION)))
	assert_eq(result.get("snapshot"), recorder.capture(w, GENERATION))
	assert_eq(result.get("rejected"), 0)
	assert_eq(result.get("aborted"), false)
	assert_true(not owner.step())
	assert_true(w.validate().is_empty())
	return w.tick


func test_session_parity_to_victory_and_timeout() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var infantry := [&"militia", 0, Vector2(1800, 350)]
	var enemy := [&"militia", 1, Vector2(1840, 350)]
	var bow := [&"archer", 0, Vector2(1800, 350)]
	var opposing := [&"archer", 1, Vector2(2110, 350)]
	var breach := [[&"swordsman", 0, Vector2(550, 300)]]
	for x in 6:
		for y in 4:
			breach.append([&"musketeer", 1, Vector2(1190 + 40 * x, 275 + 30 * y)])
	var cases: Array[Array] = [
		[infantry, enemy],
		[bow, enemy],
		[bow, opposing],
		[[&"archer", 0, Vector2(985, 365)], [&"archer", 1, Vector2(1215, 365)]],
		[infantry, [&"militia", 1, Vector2(2750, 332)]],
		[[&"archer", 0, Vector2(540, 170)], [&"militia", 1, Vector2(1150, 170)]],
		[bow, opposing, [&"archer", 1, Vector2(2080, 310)], [&"archer", 0, Vector2(1800, 230)]],
		breach,
		[infantry, [&"militia", 1, Vector2(172, 310)]],
		[
			[&"swordsman", 0, Vector2(550, 320)],
			[&"greatsword", 1, Vector2(275, 313)],
			[&"greatsword", 1, Vector2(334, 310)],
			[&"greatsword", 1, Vector2(364, 310)]
		],
		[[&"militia", 0, Vector2(1760, 10)], [&"militia", 1, Vector2(1220, 320)]],
		[[&"archer", 0, Vector2(996, 40)], [&"militia", 1, Vector2(1220, 320)]],
		[[&"militia", 0, Vector2(1760, 10)], [&"swordsman", 1, Vector2(830, 495)]],
		[
			[&"militia", 0, Vector2(1760, 10)],
			[&"musketeer", 1, Vector2(515, 495)],
			[&"militia", 1, Vector2(830, 495)],
			[&"militia", 1, Vector2(790, 540)]
		],
	]
	for kind in SiegeSession.ADMITTED:
		cases.append(
			[
				[kind, 0, Vector2(1800, 350)],
				[&"halberdier", 1, Vector2(1840, 350)],
				[&"crossbowman", 1, Vector2(2060, 340)]
			]
		)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(SiegeSession.start(db, 71, GENERATION, cases[0], 400) == null)
		return
	var compared := 0
	for index in cases.size():
		for seed_value: int in [71, 1708]:
			var ticks := _battle(
				db,
				seed_value,
				index,
				cases[index],
				1750 if index in [10, 11] else 1000 if index in [8, 9] else 400,
				index >= 3
			)
			assert_true(ticks > 0)
			compared += ticks
	print("NativeSiegeSession: %d full runs, %d exact ticks" % [cases.size() * 2, compared])


func test_session_refuses_bad_inputs_before_writing() -> void:
	var db := GameDB.load_default(20)
	var a := [&"archer", 0, Vector2(1800, 350)]
	var b := [&"militia", 1, Vector2(1840, 350)]
	for rows: Array in [
		[a],
		[[&"archer", 0, Vector2(1800, 350), 500], b],
		[[&"captain", 0, Vector2(1800, 350)], b],
		[a, [&"militia", 1, Vector2.INF]]
	]:
		assert_true(SiegeSession.start(db, 71, 1, rows, 500) == null)
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var owner := SiegeSession.start(db, 71, GENERATION, [a, b], 500)
	assert_true(owner != null)
	if owner == null:
		return
	var before := owner.snapshot()
	for command: Array in [
		[C.HOLD_FIRE, 1, C.OPEN, -1],
		[C.OPEN],
		[C.FREE_FIRE, 2],
		[777, 1],
		[C.MOVE, 2, 2100, 330],
		[C.MOVE, 1],
		[C.ATTACK, 1, 1, 0],
		[C.ATTACK, 1, 2, 1],
		[C.ATTACK, 1, 99, 0],
		[C.ATTACK, 1],
		[C.MOVE, 2, 0, 0],
		[C.FREE_FIRE, 1, C.MOVE, 1, 1400, 200]
	]:
		assert_true(not owner.step(PackedInt64Array(command)))
		assert_eq(owner.snapshot(), before)
	for key: Array in [[GENERATION + 1, 1], [GENERATION, 0], [GENERATION, 2]]:
		assert_eq(owner._native.call(&"step", key[0], key[1], PackedInt64Array()), false)
		assert_eq(owner.snapshot(), before)
	assert_true(owner.step())
	assert_eq(owner._native.call(&"step", GENERATION, 1, PackedInt64Array()), false)
	assert_eq(before[2], 0)
	before[0] = 777
	assert_eq(owner.snapshot()[0], SiegeSession.VERSION)
	assert_eq(owner.frame().get("rejected"), 16)


func test_session_replay_is_independent_of_snapshot_frequency() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var roster := [[&"militia", 0, Vector2(1760, 10)], [&"militia", 1, Vector2(1220, 320)]]
	var eager := SiegeSession.start(db, 1785, GENERATION, roster, 1750, true)
	var sparse := SiegeSession.start(db, 1785, GENERATION, roster, 1750, true)
	var unattended := SiegeSession.start(db, 1785, GENERATION, roster, 1750, true)
	if eager == null or sparse == null or unattended == null:
		assert_true(false, "admission failed")
		return
	var commands: Dictionary[int,PackedInt64Array] = {
		1: PackedInt64Array([C.OPEN, 2]),
		2: PackedInt64Array([C.MARCH_KEEP, 2]),
		101: PackedInt64Array([C.CLOSE, 2])
	}
	var final := PackedInt64Array()
	for tick in range(1, 1751):
		var input: PackedInt64Array = commands.get(tick, PackedInt64Array())
		for session: SiegeSession in [eager, sparse, unattended]:
			if not session.step(input):
				assert_true(false, "stopped at %d" % tick)
				return
		final = eager.snapshot()
		if tick % 4 == 0:
			assert_eq(sparse.snapshot(), final)
		if final[5] == SiegeBattle.Phase.FINISHED:
			break
	assert_eq(final[4], 1)
	assert_eq(final[5], SiegeBattle.Phase.FINISHED)
	assert_eq(sparse.snapshot(), final)
	assert_eq(unattended.snapshot(), final)
	assert_eq(unattended.frame(), eager.frame())
	assert_eq(unattended.frame().get("commands"), 3)
	assert_true(not unattended.step())


func test_battlements_until_night() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var kinds := [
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
	]
	var troops := [
		[&"militia", 0, Vector2(960, 192)],
		[&"militia", 0, Vector2(485, 164)],
		[&"archer", 1, Vector2(1225, 200)],
		[&"swordsman", 1, Vector2(1260, 180)],
		[&"militia", 1, Vector2(1290, 202)]
	]
	var total := 0
	for i in kinds.size():
		var batteries := [[1, kinds[i]]]
		for seed_value: int in [71, 1708]:
			var ticks := _battle(db, seed_value, 100 + i, troops, 300, true, {"towers": batteries})
			assert_true(ticks > 0)
			total += ticks
	print("NativeSiegeSession: tower runs, %d exact ticks" % total)
	assert_true(
		(
			SiegeSession.start(
				db, 71, 1, troops, 300, true, {"towers": [[1, &"arrow"], [1, &"cannon"]]}
			)
			== null
		)
	)
	assert_true(
		SiegeSession.start(db, 71, 1, troops, 300, true, {"towers": [[1, &"unknown"]]}) == null
	)


func test_hardware_until_night() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var kinds := [
		&"ladder",
		&"ram",
		&"miner",
		&"barrel_raider",
		&"petardier",
		&"catapult",
		&"ballista",
		&"bombard"
	]
	var troops := [[&"militia", 0, Vector2(500, 180)], [&"militia", 1, Vector2(1660, 110)]]
	var total := 0
	for i in kinds.size():
		var works := {"machines": [[1, kinds[i], Vector2(1310, 205)]]}
		for towers: Array in [[], [[1, &"arrow"], [3, &"watch"]]]:
			works["towers"] = towers
			var ticks := _battle(db, 71, 200 + i, troops, 450, true, works)
			assert_true(ticks > 0)
			total += ticks
	var combo := {
		"machines":
		[
			[1, &"ram", Vector2(1400, 190)],
			[1, &"catapult", Vector2(1570, 210)],
			[1, &"miner", Vector2(1230, 214)]
		],
		"towers": [[1, &"trapper"], [3, &"catapult"]],
		"traps": [[1, &"tar_pit"]]
	}
	for x: int in [1000, 1190]:
		var line := troops.duplicate()
		line.append([&"archer", 0, Vector2(x, 190)])
		var ticks := _battle(db, 71, 208 + x, line, 560, true, combo)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: machine runs, %d exact ticks" % total)


func test_hazards_until_night() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var kinds := [&"stakes", &"tar_pit", &"moat", &"mine", &"caltrops", &"ward_rune"]
	var troops := [
		[&"militia", 0, Vector2(500, 170)],
		[&"militia", 1, Vector2(1220, 190)],
		[&"archer", 1, Vector2(1220, 220)],
		[&"militia", 1, Vector2(1220, 160)]
	]
	var total := 0
	for i in kinds.size():
		var works := {"traps": [[1, kinds[i]]], "machines": [[1, &"ram", Vector2(1310, 205)]]}
		var ticks := _battle(db, 71, 300 + i, troops, 300, true, works)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: trap runs, %d exact ticks" % total)


func test_close_ranks_after_losses() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var cases: Array[Array] = [
		[[&"militia", 0, Vector2(500, 160), 4], [&"archer", 1, Vector2(1710, 300), 6]],
		[[&"militia", 0, Vector2(500, 160), 4], [&"archer", 1, Vector2(1210, 191), 6]],
		[[&"archer", 0, Vector2(1390, 190), 6], [&"archer", 1, Vector2(1610, 193), 6]],
		[[&"militia", 0, Vector2(1450, 190), 6], [&"militia", 1, Vector2(1490, 190), 6]],
		[
			[&"militia", 0, Vector2(500, 70), 5],
			[&"crossbowman", 1, Vector2(1320, 199), 4],
			[&"archer", 0, Vector2(1500, 185), 5]
		]
	]
	var total := 0
	for i in cases.size():
		var works := {"towers": [[1, &"arrow"]]} if i == 1 else {}
		var ticks := _battle(db, 71, 400 + i, cases[i], 350, true, works)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: close ranks, %d exact ticks" % total)


func test_march_formation_through_the_gate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var total := 0
	for i in 5:
		var rows := [
			[&"militia", 0, Vector2(1760, 54), 4],
			[&"militia", 1, Vector2(1220, 320), [2, 4, 6, 8, 8][i]]
		]
		var works := {"towers": [[1, &"arrow"]]} if i == 4 else {}
		var ticks := _battle(db, 71, 500 + i, rows, 990, true, works)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: march formation, %d exact ticks" % total)


func test_direct_order_turns_and_finishes() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var total := 0
	for i in 4:
		var a := [&"militia", 0, Vector2(700, 130), 4]
		var b := [&"swordsman", 1, Vector2(1630, 320), 4]
		if i == 2:
			a[2] = Vector2(1640, 187)
			b[2] = Vector2(2400, 187)
		var ticks := _battle(db, 184, 510 + i, [a, b], 350, true)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: direct travel, %d exact ticks" % total)


func test_focus_command_tracks_contact_and_casualties() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var total := 0
	var cases: Array[Array] = [
		[[&"militia", 0, Vector2(1570, 320)], [&"swordsman", 1, Vector2(1730, 320)]],
		[[&"militia", 0, Vector2(1550, 320), 6], [&"swordsman", 1, Vector2(1780, 330), 6]],
		[[&"archer", 0, Vector2(1650, 320), 6], [&"archer", 1, Vector2(2160, 330), 6]],
		[[&"militia", 0, Vector2(1650, 320), 4], [&"archer", 1, Vector2(1790, 320), 4]],
		[
			[&"militia", 0, Vector2(1670, 320), 2],
			[&"swordsman", 1, Vector2(1930, 375), 6],
			[&"militia", 0, Vector2(2050, 500), 4]
		]
	]
	for i in cases.size():
		var ticks := _battle(db, 184, 520 + i, cases[i], 600, true)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: focused attacks, %d exact ticks" % total)


func test_attack_move_engages_and_resumes() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var cases: Array[Array] = [
		[[&"militia", 0, Vector2(1570, 320)], [&"swordsman", 1, Vector2(1730, 320)]],
		[[&"militia", 0, Vector2(1650, 320), 3], [&"swordsman", 1, Vector2(1910, 345), 6]],
		[[&"archer", 0, Vector2(1610, 320), 4], [&"archer", 1, Vector2(2250, 320), 6]],
		[[&"militia", 0, Vector2(1650, 320), 4], [&"militia", 1, Vector2(1690, 320), 4]],
		[
			[&"militia", 0, Vector2(1730, 320), 2],
			[&"swordsman", 1, Vector2(2110, 375), 6],
			[&"militia", 0, Vector2(1380, 430), 3]
		]
	]
	var total := 0
	for i in cases.size():
		var ticks := _battle(db, 184, 530 + i, cases[i], 800, true)
		assert_true(ticks > 0)
		total += ticks
	print("NativeSiegeSession: advancing attacks, %d exact ticks" % total)


func test_ranged_volley_is_a_post_update_action() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var units: Array = [
		[&"archer", 0, Vector2(1600, 310), 6], [&"crossbowman", 1, Vector2(1780, 320), 6]
	]
	var ticks := _battle(db, 71, 540, units, 410, true)
	assert_true(ticks > 0)
	print("NativeSiegeSession: volley, %d exact ticks" % ticks)
