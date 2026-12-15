extends TestCase
## Bootstrap reservations are commands. Only the separate reference uses WallGarrison.

const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Codec = preload("res://src/sim/siege/siege_session_garrison.gd")
const GENERATION := 317


func _roster(count: int) -> Array:
	var spawns: Array = []
	for i in count:
		spawns.append([&"archer", 0, Vector2(500 + 40 * i, 150 + 50 * (i % 3))])
	spawns.append([&"militia", 1, Vector2(2450, 190)])
	return spawns


func _reference(db: GameDB, spawns: Array, posts: Array, balanced: bool) -> SimWorld:
	var w := SimWorld.new(db, 71, BattleSetup.FIELD)
	# Reference and candidate must not share the separation or targeting kernel.
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.army_balance = balanced
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = 550
	for row: Array in spawns:
		var team: int = row[1]
		var group := w.spawn_squad(
			row[0] as StringName,
			team,
			row[2] as Vector2,
			Vector2.RIGHT if team == 0 else Vector2.LEFT,
			row[3] as int if row.size() == 4 else 1
		)
		group.stance = SimSquad.Stance.HOLD_GROUND
	for post: Array in posts:
		var id: int = post[0]
		var section: int = post[1]
		assert_true(w.siege.mount(w, w.get_squad(id), w.siege.fortress.segments[section]))
	return w


func _match(w: SimWorld, owner: SiegeSession, r: RefCounted) -> bool:
	var expected: PackedInt64Array = r.call(&"capture", w, GENERATION)
	var current := owner.snapshot()
	if current == expected:
		return true
	for i in mini(current.size(), expected.size()):
		if current[i] != expected[i]:
			assert_true(
				false, "t%d [%d]: native %d, expected %d" % [w.tick, i, current[i], expected[i]]
			)
			return false
	assert_true(false, "t%d: size %d, expected %d" % [w.tick, current.size(), expected.size()])
	return false


func test_garrison_rejects_invalid_and_overbooked_posts() -> void:
	var db := GameDB.load_default(20)
	var spawns := _roster(9)
	var world := _reference(db, spawns, [], false)
	var full: Array = []
	for i in 9:
		full.append([i + 1, 1])
	for invalid: Variant in [
		null,
		1,
		["bad"],
		[[1]],
		[[1, 1.5]],
		[[1, -1]],
		[[0, 1]],
		[[1, 90]],
		[[10, 1]],
		[[1, 0], [1, 1]],
		full
	]:
		assert_true(Codec.encode(world, spawns, invalid).is_empty())
		if NativeBridge.enabled and NativeBridge.available():
			assert_true(
				(
					SiegeSession.start(
						db, 71, GENERATION, spawns, 550, false, {"garrison": invalid}
					)
					== null
				)
			)


func test_garrison_reserves_two_rows_in_request_order() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var spawns := _roster(8)
	var posts: Array = []
	for id: int in [6, 8, 2, 4, 3, 7, 5, 1]:
		posts.append([id, 1])
	for balanced: bool in [false, true]:
		var w := _reference(db, spawns, posts, balanced)
		var owner := SiegeSession.start(
			db, 71, GENERATION, spawns, 550, balanced, {"garrison": posts}
		)
		assert_true(owner != null)
		if owner == null:
			return
		var recorder := Recorder.new()
		for i in 24:
			if not _match(w, owner, recorder):
				return
			w.step()
			assert_true(owner.step())


func test_garrison_shoots_from_elevation() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var spawns: Array = [[&"archer", 0, Vector2(520, 188)], [&"militia", 1, Vector2(1270, 150)]]
	var posts: Array = [[1, 1]]
	var w := _reference(db, spawns, posts, false)
	var owner := SiegeSession.start(db, 71, GENERATION, spawns, 550, false, {"garrison": posts})
	assert_true(owner != null)
	if owner == null:
		return
	var recorder := Recorder.new()
	var launched := false
	for i in 80:
		w.step()
		assert_true(owner.step())
		if not _match(w, owner, recorder):
			return
		launched = launched or not w.projectiles.active.is_empty()
		if w.siege.winner != -1:
			break
	assert_true(launched)


func test_garrison_lands_beside_occupied_ground_after_breach() -> void:
	for count: int in [1, 4, 7, 8]:
		_drop_guard(count)


func _drop_guard(count: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var wall := SiegeBattle.new(db.siege, BattleSetup.FIELD).fortress
	var desired := wall.face(wall.segments[1], 0, 18.0 + db.units[&"militia"].radius)
	var spawns: Array = [
		[&"militia", 0, Vector2(500, 170), count],
		[&"militia", 0, desired],
		[&"militia", 1, Vector2(1840, 190)]
	]
	var posts: Array = [[1, 1]]
	var machines: Array = [[1, &"ram", Vector2(1250, 190)], [1, &"ram", Vector2(1260, 215)]]
	var w := _reference(db, spawns, posts, false)
	for row: Array in machines:
		w.siege.add_machine(row[1] as StringName, row[0] as int, row[2] as Vector2)
	var owner := SiegeSession.start(
		db, 71, GENERATION, spawns, 550, false, {"garrison": posts, "machines": machines}
	)
	assert_true(owner != null)
	if owner == null:
		return
	var recorder := Recorder.new()
	var guard := w.get_unit(1)
	var breach_tick := -1
	for i in 550:
		w.step()
		if not owner.step():
			assert_true(false, "owner refused tick %d" % w.tick)
			return
		if not _match(w, owner, recorder):
			return
		if breach_tick < 0 and w.siege.fortress.segments[1].hp == 0:
			breach_tick = w.tick
			assert_eq(guard.z, 0.0)
			assert_eq(w.get_squad(1).wall_section, -1)
			assert_true(guard.pos != desired)
			assert_eq(guard.hp, guard.max_hp - maxi(1, guard.max_hp / 6))
		if (breach_tick > 0 and w.tick >= breach_tick + 10) or w.siege.winner != -1:
			break
	assert_true(breach_tick > 0)


func test_garrison_two_companies_share_eight_places_but_not_nine() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var spawns := [
		[&"archer", 0, Vector2(580, 170), 3],
		[&"archer", 0, Vector2(590, 194), 5],
		[&"militia", 1, Vector2(1320, 180), 8]
	]
	for posts: Array in [[[1, 1], [2, 1]], [[2, 1], [1, 1]]]:
		var w := _reference(db, spawns, posts, true)
		var owner := SiegeSession.start(db, 71, GENERATION, spawns, 550, true, {"garrison": posts})
		assert_true(owner != null)
		if owner == null:
			return
		var recorder := Recorder.new()
		for i in 120:
			if not _match(w, owner, recorder):
				return
			if w.siege.winner != -1:
				break
			w.step()
			assert_true(owner.step())
	spawns[0][3] = 4
	assert_true(
		(
			SiegeSession.start(
				db, 71, GENERATION, spawns, 550, true, {"garrison": [[1, 1], [2, 1]]}
			)
			== null
		)
	)
