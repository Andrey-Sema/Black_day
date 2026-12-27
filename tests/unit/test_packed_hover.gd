extends TestCase
## Synthetic accepted display packets isolate geometry, gaps and fallback.
## The large native audit independently compares actual published frames.

const GENERATION: int = 71343

var _w: SimWorld
var _display: SiegeDisplay


func before_each() -> void:
	_w = SimWorld.new(load_db(), 77, Rect2(-256, -256, 1800, 1200))
	_w.cpp_owner = SiegeSession.new()
	_w.cpp_generation = GENERATION
	_w.tick = 1
	_w.cpp_ticks = 1
	_display = SiegeDisplay.new()
	assert_true(_display.begin(GENERATION, 0, 0))


func test_exact_picks_including_ties_elevation_and_rider_edges() -> void:
	var a := _w.spawn_squad(&"pikeman", 0, Vector2(100, 160), Vector2.RIGHT, 1)
	var b := _w.spawn_squad(&"pikeman", 0, Vector2(100, 160), Vector2.RIGHT, 1)
	var horse := _w.spawn_squad(&"gendarme", 1, Vector2(132, 170), Vector2.LEFT, 1)
	var upper := _w.spawn_squad(&"archer", 1, Vector2(-100, 40), Vector2.LEFT, 1)
	if a == null or b == null or horse == null or upper == null:
		fail("expected four squads")
		return
	upper.members[0].z = 60
	horse.members[0].prev_pos -= Vector2(13.7, 4.1)
	a.members[0].prev_pos += Vector2(-2.4, 0.6)
	b.members[0].pos = a.members[0].pos
	b.members[0].prev_pos = a.members[0].prev_pos
	var hover := PackedHover.new()
	assert_true(hover.prepare(_w, _publish(1, 0)))
	for alpha: float in [0.0, 0.37, 1.0]:
		var points: Array[Vector2] = [Vector2(-99999, -99999)]
		for u in _w.units:
			var box := BattleSpace.body_rect(u, BattleSpace.unit_position(u, alpha))
			points.append_array(
				[box.position, box.end, box.get_center(), box.end - Vector2(0.01, 0.01)]
			)
		for point in points:
			for team in 2:
				_compare(hover, point, alpha, team)
		# Exact tie: existing world order chooses the first of the overlapping pikemen.
		var center := (
			BattleSpace
			. body_rect(a.members[0], BattleSpace.unit_position(a.members[0], alpha))
			. get_center()
		)
		assert_eq(hover.units_at(center, alpha, 0)[0], a.members[0].id)


func test_immutable_frame_reuse_gaps_roster_and_reserve_gate() -> void:
	var a := _w.spawn_squad(&"pikeman", 0, Vector2(100, 160), Vector2.RIGHT, 1)
	var b := _w.spawn_squad(&"archer", 1, Vector2(150, 160), Vector2.LEFT, 1)
	if a == null or b == null:
		fail("expected squads")
		return
	var hover := PackedHover.new()
	var first := _publish(1, 0)
	var read := PackedBattleRead.capture(_w, first)
	assert_true(read != null)
	if read == null:
		return
	var initial := read.actors()
	var modified := read.actors()
	modified[0] = -999
	assert_eq(read.actors(), initial, "returned packed rows are independent copies")
	assert_true(hover.prepare(_w, first))
	assert_eq(hover.rebuilt, 1)
	assert_true(hover.prepare(_w, first))
	assert_eq(hover.rebuilt, 1, "same accepted frame reuses held view")

	_step_view()
	a.members[0].prev_pos = a.members[0].pos
	a.members[0].pos += Vector2(7.5, 2.0)
	var second := _publish(2, 1)
	assert_false(read.current(_w, first))
	var old_source: PackedFloat64Array = first.presentation.actors
	old_source[0] = -888
	assert_eq(
		read.actors(), initial, "old snapshot survives newer publication and source alias mutation"
	)
	assert_true(hover.prepare(_w, second))
	assert_eq(hover.reused, 1)
	_compare(hover, BattleSpace.unit_position(a.members[0], 1.0), 1.0, 0)

	_step_view()
	_publish(3, 2)
	_step_view()
	var fourth := _publish(4, 3)
	assert_true(hover.prepare(_w, fourth))
	assert_eq(hover.rebuilt, 2, "skipped accepted frame rebuilds full row metadata")

	_step_view()
	var c := _w.spawn_squad(&"gendarme", 0, Vector2(350, 210), Vector2.RIGHT, 1)
	assert_true(c != null)
	assert_true(hover.prepare(_w, _publish(5, 4)))
	assert_eq(hover.rebuilt, 2, "new roster does not rebuild already verified geometry")
	assert_eq(hover.roster_updates, 1, "new squad metadata must be registered")

	_step_view()
	var lost := b.members[0].id
	b.members[0].hp = 0
	b.members[0].state = SimUnit.State.DEAD
	_w._remove_dead()
	assert_true(hover.prepare(_w, _publish(6, 5, PackedInt32Array([lost]))))
	assert_eq(hover.rebuilt, 2, "death must not require a metadata rebuild")

	# Reserve route must not continue consulting the last native display.
	_w.cpp_generation = 0
	_w.cpp_owner = null
	assert_false(hover.prepare(_w, _display.latest()))
	assert_eq(hover.units_at(Vector2.ZERO, 1.0, 0), PackedInt32Array([-1, -1]))


func test_wrong_generation_stale_tick_and_invalid_actor_rows_are_refused() -> void:
	_w.spawn_squad(&"pikeman", 0, Vector2(80, 120), Vector2.RIGHT, 1)
	var frame := _publish(1, 0)
	assert_true(PackedBattleRead.capture(_w, frame) != null)
	_w.cpp_generation += 1
	assert_true(PackedBattleRead.capture(_w, frame) == null)
	_w.cpp_generation = GENERATION
	_step_view()
	assert_true(PackedBattleRead.capture(_w, frame) == null)
	var bad := _publish(2, 1, PackedInt32Array(), true)
	assert_true(PackedBattleRead.capture(_w, bad) == null)


func test_visible_route_opt_in_shadow_and_reserve_fallback() -> void:
	var squad := _w.spawn_squad(&"pikeman", 0, Vector2(100, 160), Vector2.RIGHT, 1)
	if squad == null:
		fail("expected squad")
		return
	_publish(1, 0)
	var hint := HoverHint.new()
	hint._point = (
		BattleSpace
		. body_rect(squad.members[0], BattleSpace.unit_position(squad.members[0], 1.0))
		. get_center()
	)
	var expected := HoverHint.pick(_w, hint._point, 1.0, 0)
	assert_eq(expected, [HoverHint.Kind.SQUAD, squad.id] as Array[int])
	assert_eq(hint._pick_visible(_w, 1.0, 0, _display), expected, "default legacy")
	hint._packed_check = PackedHover.new()
	assert_eq(hint._pick_visible(_w, 1.0, 0, _display), expected, "shadow legacy")
	hint._packed_view = true
	assert_eq(hint._pick_visible(_w, 1.0, 0, _display), expected, "opt-in packed")
	assert_eq(hint._packed_check.rebuilt, 1, "one capture for this accepted serial")
	_w.cpp_owner = null
	_w.cpp_generation = 0
	assert_eq(hint._pick_visible(_w, 1.0, 0, _display), expected, "reserve legacy")
	assert_eq(hint._packed_check.units_at(hint._point, 1.0, 0), PackedInt32Array([-1, -1]))
	assert_eq(hint._pick_visible(_w, 1.0, 0, null), expected, "missing display legacy")
	hint.free()


func _step_view() -> void:
	_w.tick += 1
	_w.cpp_ticks = _w.tick


func _publish(
	serial: int, base: int, gone: PackedInt32Array = PackedInt32Array(), bad: bool = false
) -> SiegeDisplayFrame:
	var rows := PackedFloat64Array()
	for u in _w.units:
		rows.append_array(
			[
				u.id,
				u.squad_id,
				0,
				u.team,
				u.hp,
				u.max_hp,
				u.pos.x,
				u.pos.y,
				u.z,
				u.velocity.x,
				u.velocity.y,
				int(u.state),
				u.target_id,
				u.cooldown_ticks,
				u.cursed_until,
				int(u.withdrawing),
				u.slow_until,
				u.slow_factor,
				u.run_ticks,
				u.still_ticks,
				u.engaged_ticks,
				u.prev_pos.x,
				u.prev_pos.y
			]
		)
	if bad:
		rows.resize(rows.size() - 1)
	var squads := PackedFloat64Array()
	squads.resize(26 * _w.squads.size())
	var roster := PackedFloat64Array()
	roster.resize(4 * _w.squads.size())
	for i in _w.squads.size():
		squads[i * 26] = _w.squads[i].id
	var state := {
		"version": 1,
		"generation": GENERATION,
		"tick": _w.tick,
		"through": 0,
		"winner": -1,
		"serial": serial,
		"base": base,
		"actors": rows,
		"squads": squads,
		"roster": roster,
		"actor_gone": gone,
		"actor_facts": PackedInt32Array()
	}
	var batch := {
		"version": 1,
		"generation": GENERATION,
		"tick": _w.tick,
		"through": 0,
		"after": 0,
		"order": [],
		"events": []
	}
	assert_eq(_display.publish_stream(state, batch), SiegeDisplay.Result.ACCEPTED)
	return _display.latest()


func _compare(hover: PackedHover, point: Vector2, alpha: float, team: int) -> void:
	var old := Selection.units_at(_w.units, point, BattleSpace.PROJECTION, alpha, team)
	var ids := PackedInt32Array([-1, -1])
	for index in 2:
		if old[index] != null:
			ids[index] = old[index].id
	assert_eq(hover.units_at(point, alpha, team), ids, "%s alpha %s team %d" % [point, alpha, team])
	assert_eq(
		HoverHint.pick_packed(_w, point, alpha, team, hover), HoverHint.pick(_w, point, alpha, team)
	)
