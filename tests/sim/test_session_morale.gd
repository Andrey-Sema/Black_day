extends TestCase
## BattleMorale and FieldMedic are only used here, never as runtime callbacks.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 717


func _match(w: SimWorld, owner: SiegeSession, recorder: RefCounted, label: String) -> bool:
	var expected: PackedInt64Array = recorder.call(&"capture", w, GENERATION)
	var actual := owner.snapshot()
	if actual == expected:
		return true
	for i in mini(actual.size(), expected.size()):
		if expected[i] != actual[i]:
			assert_true(
				false,
				"%s t%d [%d] expected %d, got %d" % [label, w.tick, i, expected[i], actual[i]]
			)
			return false
	assert_true(
		false, "%s t%d size expected %d, got %d" % [label, w.tick, expected.size(), actual.size()]
	)
	return false


func _case(
	label: String, spawns: Array, wounds: Array, ticks: int, duration: int = 500, posts: Array = []
) -> SimWorld:
	var db := GameDB.load_default(20)
	var works := {"morale": true, "wounds": wounds, "garrison": posts}
	var owner := SiegeSession.start(db, 71, GENERATION, spawns, duration, false, works)
	if owner == null:
		fail(label + " start")
		return null
	var w := SimWorld.new(db, 71, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = duration
	w.morale = BattleMorale.new()
	for row: Array in spawns:
		var team: int = row[1]
		var facing := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var group := w.spawn_squad(
			row[0] as StringName, team, row[2] as Vector2, facing, row[3] as int
		)
		group.stance = SimSquad.Stance.HOLD_GROUND
	for post: Array in posts:
		var sq: int = post[0]
		var id: int = post[1]
		assert_true(w.siege.mount(w, w.get_squad(sq), w.siege.fortress.segment(id)))
	for injury: Array in wounds:
		w.get_unit(injury[0] as int).hp = injury[1] as int
	var rec := Recorder.new()
	if not _match(w, owner, rec, label):
		return null
	for t in ticks:
		if not owner.step():
			fail(label + " refused at %d" % t)
			return null
		w.step()
		if not _match(w, owner, rec, label):
			return null
		if w.siege.winner == 1:
			break
	return w


func test_wounded_and_field_medic() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"medic", 0, Vector2(420, 290), 2],
		[&"militia", 0, Vector2(510, 290), 3],
		[&"militia", 1, Vector2(2050, 390), 1]
	]
	var wounds := [[3, 8], [4, 8], [5, 8]]
	var w := _case("wounded", team, wounds, 21)
	if w != null:
		assert_eq(w.get_unit(3).hp, 24)
		assert_eq(w.get_unit(4).hp, 24)
		assert_eq(w.get_unit(5).hp, 8)
		assert_true(w.get_unit(3).withdrawing)
		assert_true(w.get_unit(3).pos.x < 510)
	w = _case("return", team, wounds, 245)
	if w != null:
		assert_true(not w.get_unit(3).withdrawing)
		assert_eq(w.get_unit(3).hp, w.get_unit(3).max_hp)


func test_night_does_not_run_field_treatment() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"medic", 0, Vector2(420, 290), 1],
		[&"militia", 0, Vector2(510, 290), 1],
		[&"militia", 1, Vector2(2050, 390), 1]
	]
	var w := _case("night", team, [[2, 9]], 80, 21)
	if w != null:
		assert_eq(w.get_unit(2).hp, 25)
		assert_eq(w.siege.phase, SiegeBattle.Phase.NIGHT)


func test_route_exit_and_regroup() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [[&"militia", 0, Vector2(490, 290), 8], [&"militia", 1, Vector2(2020, 390), 1]]
	var wounds := [[1, 8], [2, 8], [3, 8], [4, 8], [5, 8], [6, 8], [7, 8], [8, 8]]
	var w := _case("broken", team, wounds, 52)
	if w != null:
		assert_true(w.get_squad(1).broken and w.get_squad(1).routed)
	w = _case("rally", team, wounds.slice(0, 6), 145)
	if w != null:
		assert_true(not w.get_squad(1).routed)
		assert_eq(w.get_squad(1).rallies, 1)
	team[0][2] = Vector2(80, 290)
	w = _case("fled", team, wounds, 120)
	if w != null:
		assert_eq(w.morale.escaped.get(1), 8)
		assert_eq(w.siege.winner, 1)


func test_leader_support_and_loss() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"captain", 0, Vector2(1580, 250), 1],
		[&"militia", 0, Vector2(1480, 290), 2],
		[&"standard", 0, Vector2(1400, 340), 1],
		[&"drummer", 0, Vector2(1240, 240), 1],
		[&"greatsword", 1, Vector2(1620, 250), 1]
	]
	var w := _case("leader", team, [], 38)
	if w != null:
		assert_true(w.get_squad(2).led)
	w = _case("grief", team, [[1, 1]], 17)
	if w != null:
		assert_true(w.get_unit(1) == null)
		assert_true(w.get_squad(2).shock > 0)


func test_invalid_care_payload() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var team := [[&"medic", 0, Vector2(420, 290), 1], [&"militia", 1, Vector2(2050, 390), 1]]
	for injuries: Array in [[[1, 0]], [[1, 2], [1, 3]], [[3, 1]], [[1, 98765]], [[1.5, 1]]]:
		assert_true(
			(
				SiegeSession.start(
					db, 71, GENERATION, team, 500, false, {"morale": true, "wounds": injuries}
				)
				== null
			)
		)


func test_grade_separation_and_medic_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var troops := [
		[&"archer", 0, Vector2(520, 188), 2],
		[&"medic", 0, Vector2(1010, 172), 1],
		[&"militia", 1, Vector2(2100, 256), 1]
	]
	var w := _case("ground below wall", troops, [[1, 5]], 56, 500, [[1, 1]])
	if w != null:
		assert_eq(w.get_unit(1).hp, 5)
		assert_true(w.get_unit(1).withdrawing)
	troops[1][2] = Vector2(650, 220)
	w = _case("medic on wall", troops, [[1, 5]], 59, 500, [[1, 1], [2, 1]])
	if w != null:
		assert_eq(w.get_unit(1).hp, 53)
		assert_false(w.get_unit(1).withdrawing)


func test_wounded_generals_and_cleave() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var troops := [[&"captain", 1, Vector2(1760, 258), 1], [&"militia", 0, Vector2(560, 258), 1]]
	var w := _case("hero", troops, [[1, 30]], 64)
	if w != null:
		assert_true(w.get_unit(1).withdrawing)
		assert_eq(w.get_unit(1).pos, Vector2(1760, 258))
	troops[1] = [&"militia", 0, Vector2(1720, 258), 8]
	w = _case("sweep", troops, [], 1)
	if w != null:
		var wounded := 0
		for unit in w.get_squad(2).members:
			if unit.hp < unit.max_hp:
				wounded += 1
		assert_true(wounded >= 2)
	_case("sweep duration", troops, [], 140)


func test_weighted_target_and_wounded_rows() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var troops := [
		[&"archer", 0, Vector2(1510, 242), 3],
		[&"militia", 0, Vector2(1580, 242), 3],
		[&"swordsman", 1, Vector2(1780, 234), 4],
		[&"medic", 1, Vector2(1840, 295), 2],
		[&"slinger", 1, Vector2(1890, 250), 3]
	]
	_case("frontline", troops, [[4, 18], [9, 40], [10, 6]], 260)
	var skirmish := [
		[&"slinger", 0, Vector2(1500, 210), 4],
		[&"medic", 1, Vector2(1810, 210), 2],
		[&"militia", 1, Vector2(1750, 210), 3]
	]
	_case("specialist", skirmish, [], 250)


func test_broken_rampart_and_attacker_rout() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [[&"archer", 0, Vector2(470, 160), 8], [&"militia", 1, Vector2(2200, 290), 1]]
	var wounds := [[1, 3], [2, 3], [3, 3], [4, 3], [5, 3], [6, 3], [7, 3], [8, 3]]
	var w := _case("dismount", team, wounds, 38, 500, [[1, 1]])
	if w != null:
		assert_eq(w.get_squad(1).wall_section, -1)
		assert_true(w.get_squad(1).routed)
	team = [
		[&"militia", 1, Vector2(1950, 330), 8],
		[&"militia", 0, Vector2(2020, 330), 1],
		[&"militia", 0, Vector2(2020, 390), 1],
		[&"militia", 0, Vector2(2020, 270), 1],
		[&"militia", 0, Vector2(530, 270), 1]
	]
	w = _case("attack routed", team, wounds, 125)
	if w != null:
		assert_eq(w.siege.winner, 0)


func test_rallied_defenders_remount_the_post() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [[&"archer", 0, Vector2(470, 160), 8], [&"militia", 1, Vector2(2200, 290), 1]]
	var wounds := [[1, 3], [2, 3], [3, 3], [4, 3], [5, 3], [6, 3], [7, 3]]
	var w := _case("remount", team, wounds, 365, 500, [[1, 1]])
	if w != null:
		assert_eq(w.get_squad(1).rallies, 1)
		assert_eq(w.get_squad(1).wall_section, 1)
