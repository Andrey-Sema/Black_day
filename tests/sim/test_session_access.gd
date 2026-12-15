extends TestCase
## Observe actual owner ticks, not a replay of preselected places or actions.
const C = SiegeSession.Command
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GEN := 1410


func _start(db: GameDB, rows: Array, works: Dictionary) -> SimWorld:
	var w := SimWorld.new(db, 149, BattleSetup.FIELD)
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
	assault.vigor = -1
	assault.room = 3
	assault.starting_gold = 2500
	assault.offers[&"militia"] = db.get_unit(&"militia").cost_gold
	w.assault_player = assault
	for m: Array in works.machines:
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
	for post: Array in works.garrison:
		assert_true(
			w.siege.mount(w, w.get_squad(post[0] as int), w.siege.fortress.segments[post[1] as int])
		)
	return w


func _same(w: SimWorld, owner: SiegeSession, rec: RefCounted) -> bool:
	var a: PackedInt64Array = rec.call(&"capture", w, GEN)
	var b := owner.snapshot()
	if a == b:
		return true
	for j in mini(a.size(), b.size()):
		if a[j] != b[j]:
			fail("access t%d at %d: reference=%d native=%d" % [w.tick, j, a[j], b[j]])
			return false
	fail("access t%d: sizes %s/%s" % [w.tick, a.size(), b.size()])
	return false


func _case(
	rows: Array, actions: Dictionary, ticks: int, posts: Array = [], kind: StringName = &"ladder"
) -> SimWorld:
	var db := GameDB.load_default(20)
	var works: Dictionary = {
		"expedition": {"gold": 2500, "room": 3, "offers": [&"militia"]},
		"machines": [[1, kind, Vector2(1185, 192)]],
		"garrison": posts
	}
	var w := _start(db, rows, works)
	var owner := SiegeSession.start(db, 149, GEN, rows, 1500, true, works)
	var rec := Recorder.new()
	if owner == null:
		fail("start refused")
		return w
	if not _same(w, owner, rec):
		return w
	while w.tick < ticks and w.siege.winner < 0:
		var t := w.tick + 1
		var cmd := PackedInt64Array(actions.get(t, []) as Array)
		if t == 1:
			cmd = PackedInt64Array([C.ADVANCE_ENGINE, 1, 1, 0])
		if not cmd.is_empty():
			var ids := PackedInt32Array([cmd[1]])
			match cmd[0]:
				C.ADVANCE_ENGINE:
					assert_true(
						w.queue_command(AssaultPlayerCommand.order_engine(t, cmd[1], cmd[2]))
					)
				C.MOVE:
					assert_true(
						w.queue_command(MoveCommand.create(t, ids, Vector2(cmd[2], cmd[3])))
					)
				C.ATTACK_MOVE:
					assert_true(
						w.queue_command(AttackMoveCommand.create(t, ids, Vector2(cmd[2], cmd[3])))
					)
		if not owner.step(cmd):
			fail("owner refused t%d %s" % [t, cmd])
			return w
		w.step()
		if not _same(w, owner, rec):
			return w
	return w


func _rows(count: int = 1) -> Array:
	return [[&"militia", 0, Vector2(250, 400), 1], [&"militia", 1, Vector2(1160, 192), count]]


func test_ladder_and_capture() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {25: [C.MOVE, 2, 820, 192]}, 85)
	assert_true(w.siege.fortress.segments[1].captured)
	assert_eq(w.get_squad(2).wall_since, 51)
	assert_eq(w.get_squad(2).wall_section, 1)


func test_followup_order_enters_court() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {25: [C.MOVE, 2, 820, 192], 95: [C.MOVE, 2, 820, 192]}, 160)
	assert_eq(w.get_squad(2).wall_section, -1)
	assert_true(w.get_squad(2).anchor.x < 1068)


func test_only_first_climber_owns_the_timer() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var rows := _rows()
	rows.append([&"militia", 1, Vector2(1200, 192), 1])
	var w := _case(rows, {25: [C.MOVE, 2, 820, 192], 26: [C.MOVE, 3, 820, 192]}, 160)
	assert_eq(w.get_squad(2).wall_section, 1)
	assert_eq(w.get_squad(3).wall_section, 1)
	assert_true(w.get_squad(2).wall_since < w.get_squad(3).wall_since)
	assert_true(w.get_squad(2).wall_place != w.get_squad(3).wall_place)


func test_garrison_throws_off_idle_ladder() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {}, 155, [[1, 1]])
	assert_eq(w.siege.machines[0].state, SiegeMachine.State.DESTROYED)
	assert_true(w.get_squad(1).engine_ready > 0)


func test_capture_with_engine_and_full_squad() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(5), {65: [C.ATTACK_MOVE, 2, 820, 192]}, 130, [], &"siege_tower")
	assert_true(w.siege.fortress.segments[1].captured)
	assert_eq(w.get_squad(2).wall_section, 1)


func test_contested_parapet_is_not_captured() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {25: [C.MOVE, 2, 820, 192]}, 112, [[1, 1]])
	assert_eq(w.get_squad(2).wall_section, 1)
	assert_eq(w.get_squad(1).wall_section, 1)
	assert_true(not w.siege.fortress.segments[1].captured)


func test_mid_climb_loss_cancels_reservation() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {87: [C.MOVE, 2, 820, 192]}, 135, [[1, 1]])
	assert_eq(w.siege.machines[0].state, SiegeMachine.State.DESTROYED)
	assert_eq(w.get_squad(2).wall_section, -1)
	assert_eq(w.get_squad(2).climb_machine, -1)
	assert_eq(w.get_squad(2).climb_at, 113)


func test_leave_wall_to_field() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var w := _case(_rows(), {25: [C.MOVE, 2, 820, 192], 62: [C.MOVE, 2, 1310, 192]}, 140)
	assert_eq(w.get_squad(2).wall_section, -1)
	assert_true(w.get_squad(2).anchor.x > 1132)


func test_reject_redirect_after_placement_without_consuming_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var works: Dictionary = {
		"expedition": {"gold": 2500, "room": 3, "offers": [&"militia"]},
		"machines": [[1, &"ladder", Vector2(1185, 192)]],
		"garrison": []
	}
	var owner := SiegeSession.start(db, 149, GEN, _rows(), 1500, true, works)
	assert_true(owner.step(PackedInt64Array([C.ADVANCE_ENGINE, 1, 1, 0])))
	for tick in 24:
		assert_true(owner.step())
	var at := owner.snapshot()
	assert_true(not owner.step(PackedInt64Array([C.ADVANCE_ENGINE, 1, 0, 0])))
	assert_eq(owner.snapshot(), at)
	assert_true(owner.step(PackedInt64Array([C.MOVE, 2, 820, 192])))
