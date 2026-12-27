extends TestCase
## The far side of an eastern corner is reachable through that side gate,
## even with both eastern leaves shut. A lowered grate still blocks the way.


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
