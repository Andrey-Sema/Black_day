extends TestCase
## The far side of an eastern corner is reachable through that side gate,
## even with both eastern leaves shut. A lowered grate still blocks the way.

const Lean = preload("res://tests/sim/lean_enemy.gd")
const PortalReplay = preload("res://tools/act1_defense_replay.gd")
const PortalPlay = preload("res://tools/act1_play.gd")
var _portal_gen := 71340


class PortalCase:
	var runner: SimRunner
	var state: CampaignState
	var replay: Replay
	var squad: SimSquad
	var gate: SiegeSegment
	var other: SiegeSegment
	var home: Vector2
	var generation: int


func test_a_captain_can_round_the_northeast_corner_via_the_north_gate() -> void:
	_round_corner(true)


func test_a_captain_can_round_the_southeast_corner_via_the_south_gate() -> void:
	_round_corner(false)


func test_a_pike_squad_uses_the_only_open_side_gate() -> void:
	for north: bool in [true, false]:
		_round_corner(north, &"pikeman")


func _round_corner(north: bool, kind: StringName = &"captain") -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# Keep unrelated battle pressure from deciding this navigation test.
	db.units[kind].max_hp = 60000
	db.units[kind].speed *= 2.0
	db.units[kind].march_speed *= 2.0
	var state := StoryProfile.new().prepare(db, db.story.start)
	StoryBot.prepare(db, state)
	var id := _post_at_gate(db, state, kind, north)
	if id <= 0:
		return
	assert_true(CampaignBattle.begin(state, false), "start battle")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 71235):
		fail(SiegeRefusal.text())
		return
	var fort := world.siege.fortress
	var ring := fort.ring
	var side_gate: SiegeSegment
	for section in fort.side_gates:
		if (ring.run_of(section) == SiegeRing.TOP) == north:
			side_gate = section
	var squad := world.get_squad(DataConvert.to_int(world.supplies.deployment.get(id, -1)))
	if side_gate == null or squad == null:
		fail("missing gate or squad")
		return
	var center := ring.center(side_gate)
	var outward := ring.outward(side_gate)
	var out := Vector2(fort.x + 140.0, center.y + outward.y * 180.0).round()
	var home := (center - outward * 160.0).round()
	assert_true(world.bounds.has_point(out), "corner is in field")
	assert_false(fort.all_gates.any(func(gate: SiegeSegment) -> bool: return gate.passable()))
	_gate(runner, side_gate.index, SiegeCommand.Action.LOWER_GRATE)
	_gate(runner, side_gate.index, SiegeCommand.Action.OPEN_GATE)
	assert_true(side_gate.leaves_open, "leaves open")
	assert_false(side_gate.grate_raised, "grate down")
	assert_false(side_gate.passable(), "grate blocks")
	assert_false(_move(runner, squad, out), "lowered grate must block the only way out")
	_gate(runner, side_gate.index, SiegeCommand.Action.RAISE_GRATE)
	assert_true(side_gate.passable(), "gate is passable")
	_travel(runner, squad, out, ring, side_gate)
	_travel(runner, squad, home, ring, side_gate)
	assert_true(
		ring.yard.has_point(squad.anchor), "anchor inside %s: %s" % [ring.yard, squad.anchor]
	)
	assert_eq(world.cpp_ticks, world.tick)
	assert_eq(runner.live.stopped, "")


func _post_at_gate(db: GameDB, state: CampaignState, kind: StringName, north: bool) -> int:
	var id := -1
	for row: Dictionary in state.roster:
		if StringName(str(row.get("kind"))) == kind:
			id = DataConvert.to_int(row["id"])
			break
	if id <= 0:
		fail("missing roster squad")
		return id
	if kind == &"captain":
		return id
	var wall := CampaignFort.saved_battle(db, state.fort).fortress
	for gate in wall.side_gates:
		if (wall.ring.run_of(gate) == SiegeRing.TOP) == north:
			var post := wall.ring.center(gate) - wall.ring.outward(gate) * 280.0
			assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([id]), post), "")
			return id
	fail("missing side gate")
	return -1


func _gate(runner: SimRunner, index: int, action: SiegeCommand.Action) -> void:
	var command := SiegeCommand.create(runner.world.tick + 1, action, index)
	assert_true(runner.queue_command(command), "gate action %s" % action)
	runner.start(1)
	runner.collect()


func _move(runner: SimRunner, squad: SimSquad, point: Vector2) -> bool:
	var command := MoveCommand.create(runner.world.tick + 1, PackedInt32Array([squad.id]), point)
	return runner.queue_command(command)


func _travel(
	runner: SimRunner, squad: SimSquad, point: Vector2, ring: SiegeRing, gate: SiegeSegment
) -> void:
	if not _move(runner, squad, point):
		fail("move to %s refused: %s" % [point, runner.refusal])
		return
	var used_gate := false
	for i in 550:
		runner.start(4)
		runner.collect()
		var at := squad.anchor
		used_gate = (
			used_gate
			or (absf(at.y - ring.wall_line(gate)) < ring.half_width and gate.contains(at.x))
		)
		var assembled := squad.members.all(
			func(unit: SimUnit) -> bool: return ring.outside(unit.pos) == ring.outside(point)
		)
		if (
			(squad.anchor.distance_to(point) < 8.0 and assembled)
			or not runner.live.stopped.is_empty()
		):
			break
	assert_true(used_gate, "did not traverse the side gate")
	assert_true(squad.anchor.distance_to(point) < 8.0, "%s instead of %s" % [squad.anchor, point])
	assert_true(
		squad.members.all(
			func(unit: SimUnit) -> bool: return ring.outside(unit.pos) == ring.outside(point)
		),
		"part of the formation is still on the other side"
	)


# These commands use the actual Raven morning, unchanged unit definitions,
# a paid bot preparation and a signed campaign round trip. The complete
# opposite-side pike itinerary is longer than this battle; prove each leg
# separately rather than speed up its soldiers or extend the assault.
func _portal_case(north: bool, kind: StringName, node := "") -> PortalCase:
	# At the pace of 0.41.0 a breach in the west opens a shorter way home before they get there.
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := (
		StoryProfile.new().prepare(db, db.story.start)
		if node.is_empty()
		else PortalPlay.new(db)._story_from_predecessor(node).prepare(db, node)
	)
	StoryBot.prepare(db, state)
	var fort := CampaignFort.saved_battle(db, state.fort).fortress
	var gate: SiegeSegment
	var other: SiegeSegment
	for section in fort.side_gates:
		if (fort.ring.run_of(section) == SiegeRing.TOP) == north:
			gate = section
		else:
			other = section
	var id := -1
	for row in state.roster:
		if StringName(str(row.get("kind"))) == kind:
			id = DataConvert.to_int(row["id"])
			break
	assert_true(id > 0 and gate != null and other != null)
	var home := (fort.ring.center(gate) - fort.ring.outward(gate) * 280).round()
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([id]), home), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("signed Raven morning refused")
		return null
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	_portal_gen += 2
	if not runner.begin_defense(state, _portal_gen):
		fail(SiegeRefusal.text())
		return null
	var probe := PortalCase.new()
	probe.runner = runner
	probe.state = state
	probe.replay = replay
	probe.squad = world.get_squad(DataConvert.to_int(world.supplies.deployment.get(id, -1)))
	probe.gate = world.siege.fortress.segment(gate.index)
	probe.other = world.siege.fortress.segment(other.index)
	probe.home = home
	probe.generation = _portal_gen
	assert_true(probe.squad != null)
	return probe


func _portal_take(probe: PortalCase, command: SimCommand) -> bool:
	if not probe.runner.queue_command(command):
		return false
	probe.replay.record(command)
	return true


func _portal_gate(probe: PortalCase, gate: SiegeSegment, action: SiegeCommand.Action) -> void:
	assert_true(
		_portal_take(probe, SiegeCommand.create(probe.runner.world.tick + 1, action, gate.index))
	)
	probe.runner.start(1)
	probe.runner.collect()


func _portal_move(probe: PortalCase, point: Vector2) -> bool:
	return _portal_take(
		probe,
		MoveCommand.create(probe.runner.world.tick + 1, PackedInt32Array([probe.squad.id]), point)
	)


func _portal_outside(w: SimWorld, point: Vector2) -> bool:
	return point.x >= w.siege.fortress.x or w.siege.fortress.ring.outside(point)


func _portal_only(probe: PortalCase, gate: SiegeSegment) -> void:
	assert_true(gate.passable())
	assert_true(
		probe.runner.world.siege.fortress.all_gates.all(
			func(section: SiegeSegment) -> bool: return section == gate or not section.passable()
		)
	)


# Upper bound from the unit's actual stride, the gate and both exterior
# corridors, with space for the castle's corner towers and formation assembly.
func _portal_budget(
	probe: PortalCase, point: Vector2, gate: SiegeSegment, dynamic_gates := false
) -> int:
	var w := probe.runner.world
	var ring := w.siege.fortress.ring
	var outer := point if _portal_outside(w, point) else probe.squad.anchor
	var inner := probe.squad.anchor if _portal_outside(w, point) else point
	var center := ring.center(gate)
	var padding := ring.half_width * 4.0 + probe.squad.def.radius * 4.0
	var west := ring.yard.position.x - padding
	var east := ring.yard.end.x + padding
	var along := maxf(
		absf(west - center.x) + absf(west - outer.x), absf(east - center.x) + absf(east - outer.x)
	)
	var vertical := absf(outer.y - center.y)
	if dynamic_gates:
		# The side gate can be inset hundreds of pixels from a swollen
		# end of White Mill. Bound both possible full exterior road legs,
		# including that inset, not just the straight line between gates.
		var north := ring.yard.position.y - padding
		var south := ring.yard.end.y + padding
		vertical = maxf(
			absf(center.y - north) + south - north + absf(outer.y - south),
			absf(center.y - south) + south - north + absf(outer.y - north)
		)
	var length := inner.distance_to(center) + vertical + along + 2.0 * padding
	var stride := probe.squad.def.speed / float(SimWorld.TICK_RATE)
	return mini(w.siege.assault_end - w.tick, ceili(length * 1.25 / stride))


## No replacement order is sent by this helper. Verify each live body's
## actual wall-plane crossing, not just the squad anchor or the final flag.
func _open_band(fort: SiegeFortress, section: SiegeSegment) -> Vector2:
	if not section.gate or section.hp <= 0:
		return section.band
	var half_gap := minf((section.band.y - section.band.x) * 0.5, fort.gate_half_opening)
	return Vector2(section.center() - half_gap, section.center() + half_gap)


func _passed_open(fort: SiegeFortress, before: Vector2, after: Vector2, radius: float) -> bool:
	# In White Mill the enemy can open another portal during the long
	# exterior leg. Adjacent fallen modules on the same physical plane
	# form a single wide breach: the entire body's width must fit in
	# its contiguous open bands, including a crossing at their seam.
	var sections := fort.segments + fort.ring.pieces
	for section: SiegeSegment in sections:
		if not section.passable():
			continue
		var center := fort.center(section)
		var outward := fort.outward(section)
		var first := (before - center).dot(outward)
		var last := (after - center).dot(outward)
		if first * last > 0 or absf(first - last) < 0.001:
			continue
		var cross := before.lerp(after, first / (first - last))
		var along := cross.y if outward.x != 0 else cross.x
		var aperture := _open_band(fort, section)
		if along < aperture.x or along > aperture.y:
			continue
		var bands: Array[Vector2] = []
		for neighbor: SiegeSegment in sections:
			if (
				neighbor.passable()
				and fort.outward(neighbor) == outward
				and absf((fort.center(neighbor) - center).dot(outward)) < 0.01
			):
				bands.append(_open_band(fort, neighbor))
		bands.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var covered := along - radius + 1.0
		for band: Vector2 in bands:
			if band.x <= covered + 0.01 and band.y > covered:
				covered = band.y
				if covered >= along + radius - 1.0:
					return true
	return false


func _passed_closed(fort: SiegeFortress, before: Vector2, after: Vector2, radius: float) -> bool:
	# A salient gate's true plane can lie west of the nominal courtyard
	# boundary. Check actual masonry planes, not the outside flag changing.
	for section: SiegeSegment in fort.segments + fort.ring.pieces:
		if section.passable():
			continue
		var center := fort.center(section)
		var outward := fort.outward(section)
		var first := (before - center).dot(outward)
		var last := (after - center).dot(outward)
		if first * last >= 0 or absf(first - last) < 0.001:
			continue
		var cross := before.lerp(after, first / (first - last))
		var along := cross.y if outward.x != 0 else cross.x
		if along > section.band.x + radius and along < section.band.y - radius:
			return true
	return false


func _portal_arrive(
	probe: PortalCase, point: Vector2, gate: SiegeSegment, dynamic_gates := false
) -> void:
	var w := probe.runner.world
	var fort := w.siege.fortress
	var ring := fort.ring
	var outside := _portal_outside(w, point)
	var initial := probe.squad.members.size()
	var previous: Dictionary[int, Vector2] = {}
	var crossed: Dictionary[int, bool] = {}
	for unit in probe.squad.members:
		previous[unit.id] = unit.pos
		assert_true(_portal_outside(w, unit.pos) != outside)
	var limit := _portal_budget(probe, point, gate, dynamic_gates)
	var begin := w.tick
	while w.tick - begin < limit and w.get_winner() == SimWorld.NO_WINNER:
		probe.runner.start(mini(1 if dynamic_gates else 4, limit - (w.tick - begin)))
		probe.runner.collect()
		if not probe.runner.live.stopped.is_empty() or probe.runner.last_tick_count <= 0:
			break
		for unit in probe.squad.members:
			var before: Vector2 = previous[unit.id]
			if dynamic_gates:
				if _passed_open(fort, before, unit.pos, unit.def.radius):
					crossed[unit.id] = true
				assert_false(
					_passed_closed(fort, before, unit.pos, unit.def.radius),
					"body crosses closed actual masonry: %s → %s" % [before, unit.pos]
				)
				previous[unit.id] = unit.pos
				continue
			if _portal_outside(w, before) != _portal_outside(w, unit.pos):
				assert_true(gate.passable(), "a body crossed while its only gate was shut")
				var dy := unit.pos.y - before.y
				assert_true(absf(dy) > 0.001, "crossing must traverse the side wall's plane")
				if absf(dy) > 0.001:
					var at := (ring.wall_line(gate) - before.y) / dy
					assert_true(at >= 0.0 and at <= 1.0, "wrong side's wall was crossed")
					var x := lerpf(before.x, unit.pos.x, at)
					var half_gap := minf(fort.gate_half_opening, (gate.band.y - gate.band.x) * 0.5)
					# The projection rounds each body to a Vector2; one pixel
					# tolerance is only for reconstructing this plane crossing.
					assert_true(absf(x - gate.center()) <= half_gap - unit.def.radius + 1.0)
				crossed[unit.id] = true
			previous[unit.id] = unit.pos
		if (
			probe.squad.anchor.distance_to(point) < 8.0
			and probe.squad.members.all(
				func(unit: SimUnit) -> bool: return _portal_outside(w, unit.pos) == outside
			)
		):
			break
	assert_eq(probe.squad.members.size(), initial, "navigation fixture lost a member")
	assert_eq(crossed.size(), initial, "every member must traverse the only gate")
	assert_true(
		probe.squad.anchor.distance_to(point) < 8.0,
		(
			"%s instead of %s after %d ticks (budget %d)"
			% [probe.squad.anchor, point, w.tick - begin, limit]
		)
	)
	assert_true(
		probe.squad.members.all(
			func(unit: SimUnit) -> bool: return _portal_outside(w, unit.pos) == outside
		),
		"part of the formation is still inside the other field"
	)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(probe.runner.live.stopped, "")


func _portal_proof(probe: PortalCase) -> void:
	var w := probe.runner.world
	assert_empty(w.validate())
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(PortalReplay.verify(probe.state, probe.replay, w, probe.generation + 1), "")


func test_signed_general_rounds_opposite_side_and_corner() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for north: bool in [true, false]:
		for corner: bool in [false, true]:
			var probe := _portal_case(north, &"captain")
			if probe == null:
				return
			var w := probe.runner.world
			var ring := w.siege.fortress.ring
			var point := (ring.center(probe.other) + ring.outward(probe.other) * 180).round()
			if corner:
				point.x = w.siege.fortress.x + 140
			_portal_gate(probe, probe.gate, SiegeCommand.Action.LOWER_GRATE)
			_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
			assert_true(probe.gate.leaves_open)
			assert_false(probe.gate.passable())
			assert_false(_portal_move(probe, point), "no way out while the only grate is down")
			_portal_gate(probe, probe.gate, SiegeCommand.Action.RAISE_GRATE)
			_portal_only(probe, probe.gate)
			assert_false(
				_portal_move(probe, Vector2(INF, 0)), "non-finite destination must be refused"
			)
			assert_true(_portal_move(probe, point), probe.runner.refusal)
			_portal_arrive(probe, point, probe.gate)
			assert_true(_portal_move(probe, probe.home), probe.runner.refusal)
			_portal_arrive(probe, probe.home, probe.gate)
			_portal_proof(probe)


func test_signed_general_reaches_eastern_and_western_fields_by_side_only() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for north: bool in [true, false]:
		for east: bool in [true, false]:
			var probe := _portal_case(north, &"captain")
			if probe == null:
				return
			var fort := probe.runner.world.siege.fortress
			var ring := fort.ring
			var point := Vector2(fort.x + 180, fort.segment(fort.gate_index).center())
			if not east:
				for gate in fort.all_gates:
					if gate in ring.pieces and ring.run_of(gate) == SiegeRing.REAR:
						point = ring.center(gate) + ring.outward(gate) * 180
						break
			assert_true(probe.runner.world.bounds.has_point(point))
			_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
			_portal_only(probe, probe.gate)
			assert_true(_portal_move(probe, point), probe.runner.refusal)
			_portal_arrive(probe, point, probe.gate)
			assert_true(_portal_move(probe, probe.home), probe.runner.refusal)
			_portal_arrive(probe, probe.home, probe.gate)
			_portal_proof(probe)


func test_signed_pikes_use_opposite_side_for_outbound_and_homeward_orders() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for north: bool in [true, false]:
		var probe := _portal_case(north, &"pikeman")
		if probe == null:
			return
		var ring := probe.runner.world.siege.fortress.ring
		var point := (ring.center(probe.other) + ring.outward(probe.other) * 180).round()
		_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
		_portal_only(probe, probe.gate)
		assert_true(_portal_move(probe, point), probe.runner.refusal)
		_portal_arrive(probe, point, probe.gate)
		_portal_proof(probe)
		# An actual new battle proves the reverse trip: cross the nearer
		# gate, close it, open the far gate, then route all bodies home.
		probe = _portal_case(north, &"pikeman")
		if probe == null:
			return
		ring = probe.runner.world.siege.fortress.ring
		point = (ring.center(probe.gate) + ring.outward(probe.gate) * 180).round()
		_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
		assert_true(_portal_move(probe, point), probe.runner.refusal)
		_portal_arrive(probe, point, probe.gate)
		_portal_gate(probe, probe.gate, SiegeCommand.Action.CLOSE_GATE)
		_portal_gate(probe, probe.other, SiegeCommand.Action.OPEN_GATE)
		_portal_only(probe, probe.other)
		var home := (ring.center(probe.other) - ring.outward(probe.other) * 280).round()
		assert_true(_portal_move(probe, home), probe.runner.refusal)
		_portal_arrive(probe, home, probe.other)
		_portal_proof(probe)


func test_signed_homeward_order_waits_at_closed_side_gate_until_reopened() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for north: bool in [true, false]:
		var probe := _portal_case(north, &"captain")
		if probe == null:
			return
		var w := probe.runner.world
		var ring := w.siege.fortress.ring
		var point := (ring.center(probe.gate) + ring.outward(probe.gate) * 180).round()
		_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
		assert_true(_portal_move(probe, point), probe.runner.refusal)
		_portal_arrive(probe, point, probe.gate)
		_portal_gate(probe, probe.gate, SiegeCommand.Action.LOWER_GRATE)
		assert_false(probe.gate.passable())
		assert_true(_portal_move(probe, probe.home), probe.runner.refusal)
		# Longer than the old 1200-tick queue limit, with no rescue order.
		for j in 29:
			probe.runner.start(50)
			probe.runner.collect()
			assert_true(_portal_outside(w, probe.squad.members[0].pos))
			assert_eq(probe.runner.live.stopped, "")
		assert_true(absf(probe.squad.anchor.x - probe.gate.center()) < 40.0)
		_portal_gate(probe, probe.gate, SiegeCommand.Action.RAISE_GRATE)
		_portal_arrive(probe, probe.home, probe.gate)
		_portal_proof(probe)


func test_signed_white_mill_perimeter_survives_new_breaches() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	for north: bool in [true, false]:
		for corner: bool in [false, true]:
			var probe := _portal_case(north, &"captain", "white_mill")
			if probe == null:
				return
			var w := probe.runner.world
			var ring := w.siege.fortress.ring
			var point := (ring.center(probe.other) + ring.outward(probe.other) * 180).round()
			if corner:
				point.x = w.siege.fortress.x + 140
			_portal_gate(probe, probe.gate, SiegeCommand.Action.OPEN_GATE)
			_portal_only(probe, probe.gate)
			assert_true(_portal_move(probe, point), probe.runner.refusal)
			_portal_arrive(probe, point, probe.gate, true)
			assert_true(_portal_move(probe, probe.home), probe.runner.refusal)
			_portal_arrive(probe, probe.home, probe.gate, true)
			if not corner:
				var another_open := false
				for gate: SiegeSegment in w.siege.fortress.all_gates:
					another_open = another_open or (gate != probe.gate and gate.passable())
				assert_true(another_open, "enemy opened another gate during this itinerary")
			_portal_proof(probe)
