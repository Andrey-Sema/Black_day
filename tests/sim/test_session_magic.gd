extends TestCase
## Spell choices, damage, healing and PCG progression are compared after each tick.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 818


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
	label: String,
	spawns: Array,
	wounds: Array,
	ticks: int,
	duration: int = 500,
	posts: Array = [],
	surge: int = 0
) -> SimWorld:
	var db := GameDB.load_default(20)
	if surge > 0:
		db.rules.magic.surge_min_ticks = surge
		db.rules.magic.surge_max_ticks = surge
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


func test_priest_heal_spends_an_action_then_double_casts() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"patriarch", 0, Vector2(1480, 290), 1],
		[&"militia", 0, Vector2(1430, 290), 3],
		[&"greatsword", 1, Vector2(1700, 290), 3]
	]
	var hurts := [[2, 6], [3, 6], [4, 6]]
	var w := _case("action", team, hurts, 1)
	if w != null:
		assert_eq(w.get_unit(2).hp, 45)
		assert_eq(w.get_unit(3).hp, 45)
		assert_eq(w.get_unit(4).hp, 6)
		assert_eq(w.get_unit(1).cooldown_ticks, 10)
		assert_eq(w.projectiles.active.size(), 0)
		assert_eq(w.get_squad(1).surge_at, 0)
	w = _case("double", team, hurts, 20)
	if w != null:
		assert_eq(w.projectiles.active.size(), 2)
		assert_eq(w.get_squad(1).support_ready, 21)
	_case("blessing", team, hurts, 49)


func test_double_cast_outlives_first_target_and_splashes() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"patriarch", 0, Vector2(1480, 290), 1],
		[&"greatsword", 1, Vector2(1630, 290), 1],
		[&"militia", 1, Vector2(1659, 290), 1],
		[&"militia", 1, Vector2(2050, 390), 1]
	]
	var w := _case("victim", team, [[2, 1]], 25)
	if w != null:
		assert_true(w.get_unit(2) == null)
		assert_eq(w.get_unit(3).hp, 100)
		assert_eq(w.projectiles.active.size(), 1)
	w = _case("second hit", team, [[2, 1]], 26)
	if w != null:
		assert_eq(w.get_unit(3).hp, 88)
		assert_eq(w.projectiles.active.size(), 0)


func test_life_ties_and_new_surge_clock() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"life_mage", 0, Vector2(420, 290), 2],
		[&"militia", 0, Vector2(510, 290), 2],
		[&"fire_mage", 1, Vector2(2050, 390), 1]
	]
	var w := _case("life", team, [[3, 14], [4, 14]], 1)
	if w != null:
		assert_eq(w.get_unit(3).hp, 53)
		assert_eq(w.get_unit(4).hp, 14)
		assert_eq(w.get_squad(1).support_ready, 61)
	w = _case("surges", team, [], 990, 1200)
	if w != null:
		assert_true(w.get_squad(1).surge_until > 740)
		assert_true(w.get_squad(3).surge_at > 990)


func test_surge_spends_no_random_wait_on_equal_limits() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	# A time-compressed rule fixture (only the first launch changes count).
	var team := [
		[&"fire_mage", 0, Vector2(1480, 290), 1], [&"greatsword", 1, Vector2(1640, 290), 1]
	]
	var w := _case("fixed", team, [], 20, 500, [], 16)
	if w != null:
		assert_eq(w.projectiles.active.size(), 3)
		assert_eq(w.get_squad(1).surge_at, 33)
		assert_eq(w.get_squad(1).surge_until, 77)


func test_elemental_bolts_and_counter_wards() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for kind: StringName in [&"fire_mage", &"frost_mage", &"curse_mage"]:
		var team := [[kind, 0, Vector2(1480, 290), 1], [&"greatsword", 1, Vector2(1640, 290), 1]]
		var w := _case(str(kind), team, [], 28)
		if w != null:
			var target := w.get_unit(2)
			assert_true(target.hp < target.max_hp)
			assert_eq(target.slow_until > w.tick, kind == &"frost_mage")
			assert_eq(target.cursed_until > w.tick, kind == &"curse_mage")
		team.append([&"witch_hunter", 1, Vector2(1700, 290), 1])
		w = _case("ward " + str(kind), team, [], 28)
		if w != null:
			assert_eq(w.get_unit(2).slow_until, 0)
			assert_eq(w.get_unit(2).cursed_until, 0)


func test_curse_healed_and_crowd_choice() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"curse_mage", 0, Vector2(1480, 290), 1],
		[&"greatsword", 1, Vector2(1630, 290), 1],
		[&"life_mage", 1, Vector2(1710, 290), 1]
	]
	var w := _case("cleanse", team, [], 25)
	if w != null:
		assert_true(w.get_squad(3).support_ready == 85)
		assert_eq(w.get_unit(2).cursed_until, 0)
	team[0][0] = &"fire_mage"
	team[2] = [&"greatsword", 1, Vector2(1670, 240), 4]
	_case("crowd", team, [], 42)


func test_reject_unsupported_summons_and_bare_magic() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var team := [
		[&"necromancer", 0, Vector2(1480, 290), 1], [&"greatsword", 1, Vector2(1630, 290), 1]
	]
	assert_true(SiegeSession.start(db, 71, GENERATION, team, 100, false, {"morale": true}) == null)
	team[0][0] = &"patriarch"
	assert_true(SiegeSession.start(db, 71, GENERATION, team, 100, false) == null)


func test_blessings_stack_without_self_buff() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"faith_sword", 0, Vector2(500, 200), 1],
		[&"badh_rodakh", 0, Vector2(500, 260), 1],
		[&"militia", 0, Vector2(545, 230), 1],
		[&"patriarch", 0, Vector2(810, 230), 1],
		[&"militia", 0, Vector2(420, 500), 1],
		[&"militia", 1, Vector2(2050, 390), 1]
	]
	var w := _case("blessings", team, [], 25)
	if w != null:
		assert_true(w.get_squad(3).resolve > w.get_squad(5).resolve)
	var mixed := [
		[&"badh_rodakh", 0, Vector2(1480, 290), 2],
		[&"faith_sword", 0, Vector2(1610, 290), 2],
		[&"witch_hunter", 1, Vector2(1640, 290), 2],
		[&"greatsword", 1, Vector2(1800, 290), 1]
	]
	_case("orders", mixed, [], 44)


func test_dead_hunter_ceases_ward_and_raised_patients_stay_out_of_reach() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var team := [
		[&"archer", 0, Vector2(520, 188), 2],
		[&"life_mage", 0, Vector2(1010, 172), 1],
		[&"militia", 1, Vector2(2100, 256), 1]
	]
	var w := _case("elevated", team, [[1, 5]], 2, 500, [[1, 1]])
	if w != null:
		assert_eq(w.get_unit(1).hp, 5)
	var counter := [
		[&"frost_mage", 0, Vector2(1480, 290), 1],
		[&"witch_hunter", 1, Vector2(1610, 290), 1],
		[&"greatsword", 1, Vector2(1720, 290), 1]
	]
	w = _case("ward loss", counter, [[2, 1]], 88)
	if w != null:
		assert_true(w.get_unit(2) == null)
		assert_true(w.get_unit(3).slow_until > w.tick)
