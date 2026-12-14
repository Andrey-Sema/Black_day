extends TestCase
## Reference starts on the authored campaign field. Never copy resolved gate
## states, chosen modules, landing spots or combat results into the owner.

const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GENERATION := 517
const C = SiegeSession.Command
const SAFE := [[&"militia", 0, Vector2(560, 600)], [&"militia", 1, Vector2(1920, 500)]]


func _reference(db: GameDB, act: int, spawns: Array, posts: Array) -> SimWorld:
	var w := SimWorld.new(db, 71, db.siege.march_field(true, true))
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.fortress.reshape(db.siege, act)
	w.siege.assault_end = 1100
	for row: Array in spawns:
		var team: int = row[1]
		var facing := Vector2.RIGHT if team == 0 else Vector2.LEFT
		var group := w.spawn_squad(
			row[0] as StringName,
			team,
			row[2] as Vector2,
			facing,
			row[3] as int if row.size() == 4 else 1
		)
		group.stance = SimSquad.Stance.HOLD_GROUND
	for post: Array in posts:
		var sq: int = post[0]
		var id: int = post[1]
		assert_true(w.siege.mount(w, w.get_squad(sq), w.siege.fortress.segment(id)))
	return w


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


func test_all_enclosures_and_independent_gate_commands() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var recorder := Recorder.new()
	var actions: Array[SiegeCommand.Action] = [
		SiegeCommand.Action.OPEN_GATE,
		SiegeCommand.Action.CLOSE_GATE,
		SiegeCommand.Action.RAISE_GRATE,
		SiegeCommand.Action.LOWER_GRATE
	]
	for act in 10:
		var w := _reference(db, act, SAFE, [])
		var owner := SiegeSession.start(
			db, 71, GENERATION, SAFE, 1100, false, {"ring": true, "act": act}
		)
		assert_true(owner != null, "initialization act %d" % act)
		if owner == null or not _match(w, owner, recorder, "act%d" % act):
			return
		var snapshot := owner.snapshot()
		assert_true(
			not owner.step(PackedInt64Array([C.OPEN, w.siege.fortress.gate_index, C.LOWER, 0]))
		)
		assert_eq(owner.snapshot(), snapshot)
		for gate in w.siege.fortress.gates:
			for op: int in [C.OPEN, C.LOWER, C.RAISE, C.CLOSE]:
				assert_true(
					w.queue_command(SiegeCommand.create(w.tick + 1, actions[op - 1], gate.index))
				)
				w.step()
				assert_true(owner.step(PackedInt64Array([op, gate.index])))
				if not _match(w, owner, recorder, "act%d gate%d op%d" % [act, gate.index, op]):
					return


func test_ring_posts_faces_and_corner_conflict() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var w0 := _reference(db, 1, SAFE, [])
	var wall := w0.siege.fortress
	var ring := wall.ring
	var north := wall.segments.size()
	var rear := north + ring.side_pieces
	var south := rear + ring.rear_sections().size()
	var troops: Array = []
	for i in 4:
		troops.append([&"militia", 0, Vector2(500 + i * 40, 550)])
	troops.append(SAFE[1])
	var posts: Array = [[1, 4], [2, north + 5], [3, rear + 12], [4, south + 3]]
	var w := _reference(db, 1, troops, posts)
	var owner := SiegeSession.start(
		db, 71, GENERATION, troops, 1100, false, {"ring": true, "act": 1, "garrison": posts}
	)
	assert_true(owner != null)
	if owner == null:
		return
	var recorder := Recorder.new()
	for i in 30:
		if not _match(w, owner, recorder, "four runs"):
			return
		w.step()
		assert_true(owner.step())
	var invalid: Array = [
		[[1, 0], [2, rear - 1]], [[1, wall.gate_index]], [[1, rear + 5], [2, rear + 5]]
	]
	for rows: Array in invalid:
		assert_true(
			(
				SiegeSession.start(
					db, 71, GENERATION, troops, 1100, false, {"ring": true, "garrison": rows}
				)
				== null
			)
		)


func test_breach_and_drop_on_both_fronts() -> void:
	for count: int in [1, 4, 8]:
		_check_breach(count)


func _check_breach(count: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var wall := _reference(db, 1, SAFE, []).siege.fortress
	var rear := wall.segments.size() + wall.ring.side_pieces
	for id: int in [5, 12, rear + 12]:
		var piece := wall.segment(id)
		var spawns: Array = [[&"militia", 0, Vector2(560, 600), count]]
		var center := wall.center(piece)
		var outward := wall.outward(piece)
		for dx: float in [16.0, 45.0]:
			for dy: float in [-15.0, 15.0]:
				spawns.append(
					[&"greatsword", 1, center + outward * (wall.half_width + dx) + Vector2(0, dy)]
				)
		var posts: Array = [[1, id - 1 if id == 12 else id]]
		var w := _reference(db, 1, spawns, posts)
		var owner := SiegeSession.start(
			db, 71, GENERATION, spawns, 1100, false, {"ring": true, "act": 1, "garrison": posts}
		)
		assert_true(owner != null, "refused side %d" % id)
		if owner == null:
			return
		var rec := Recorder.new()
		if not _match(w, owner, rec, "side%d initial" % id):
			return
		var breach := -1
		for i in 1100:
			w.step()
			if not owner.step():
				assert_true(false, "refused step t%d" % w.tick)
				return
			if not _match(w, owner, rec, "side%d" % id):
				return
			if breach == -1 and w.siege.fortress.segment(id).hp == 0:
				breach = w.tick
				assert_eq(w.get_squad(1).wall_section, -1)
				assert_true(w.siege.fortress.courtyard_bounds().has_point(w.get_unit(1).pos))
			if (breach > 0 and w.tick >= breach + 5) or w.siege.winner != -1:
				break
		assert_true(breach > 0, "side %d" % id)


func test_corner_volleys_without_ghost_soldiers() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var w0 := _reference(db, 0, SAFE, [])
	var fort := w0.siege.fortress
	var troops: Array = [SAFE[0]]
	for corner: Vector2 in fort.ring.corners:
		var side := 1 if corner.x > fort.ring.rear_x else -1
		var side_y := 1 if corner.y < fort.bounds.get_center().y else -1
		troops.append([&"greatsword", 1, corner + Vector2(side * 116, side_y * 76)])
	var w := _reference(db, 0, troops, [])
	var owner := SiegeSession.start(db, 71, GENERATION, troops, 1100, false, {"ring": true})
	assert_true(owner != null)
	if owner == null:
		return
	var recorder := Recorder.new()
	for i in 100:
		w.step()
		assert_true(owner.step())
		if not _match(w, owner, recorder, "windows"):
			return
		if i == 0:
			assert_eq(w.units.size(), troops.size())
			assert_eq(w.projectiles.active.size(), 4 * w.siege.corners.archers)
			for p in w.projectiles.active:
				assert_eq(p.source_id, -1)
		if w.siege.winner != -1:
			break


func test_ring_bootstrap_rejects_unrepresentable_setups() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	for bad: Dictionary in [
		{"act": 2},
		{"ring": 1},
		{"ring": true, "act": 1000},
		{"ring": true, "water": []},
		{"ring": true, "towers": [[5, &"arrow"]]}
	]:
		assert_true(SiegeSession.start(db, 71, GENERATION, SAFE, 1100, false, bad) == null)


func test_ring_spreads_uneven_guards_across_opposite_runs() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var wall := _reference(db, 1, SAFE, []).siege.fortress
	var north := wall.segments.size()
	var rear := north + wall.ring.side_pieces
	var south := rear + wall.ring.rear_sections().size()
	var troops: Array = []
	for i in 4:
		troops.append([&"militia", 0, Vector2(500 + i * 40, 550), [3, 5, 6, 7][i]])
	troops.append(SAFE[1])
	var posts := [[1, 4], [2, north + 5], [3, rear + 12], [4, south + 3]]
	var w := _reference(db, 1, troops, posts)
	var owner := SiegeSession.start(
		db, 71, GENERATION, troops, 1100, false, {"ring": true, "act": 1, "garrison": posts}
	)
	assert_true(owner != null)
	if owner == null:
		return
	var recorder := Recorder.new()
	for i in 30:
		if not _match(w, owner, recorder, "uneven pairs"):
			return
		w.step()
		assert_true(owner.step())
