extends TestCase
## Exercise production dispatch, without a tick boundary between changes.
const Snapshot = preload("res://tools/siege_baseline/snapshot.gd")
const REACH := 160.0
var _trace: Array = []
var _query: Array[SimUnit] = []
var _calls := 0
var _fallbacks := 0


func _fixture(db: GameDB) -> SimWorld:
	var world := SimWorld.new(db, 71, BattleSetup.FIELD)
	SiegeSetup.install(world, false)
	world.army_balance = true
	return world


func _begin(world: SimWorld, label: String, actor: SimUnit, reach: float) -> Array:
	var bodies := []
	for unit in world.units:
		bodies.append([unit.id, unit.def.id, unit.def.radius, unit.def.flyer])
	return [
		label,
		world.tick,
		actor.id,
		reach,
		world.max_body_radius,
		world.army_balance,
		world.morale != null,
		bodies,
		Snapshot.capture(world)
	]


func _pick(world: SimWorld, unit: SimUnit, expected: SimUnit, label: String) -> void:
	var request := _begin(world, label, unit, REACH)
	var picked := UnitAI._nearest_in_grid(world, unit, REACH, _query)
	assert_eq(picked, expected, label)
	_trace.append([request, picked.id if picked != null else -1, Snapshot.capture(world)])


func _passage(db: GameDB, gate: bool) -> void:
	var world := _fixture(db)
	var siege := world.siege
	var fort := siege.fortress
	var section := fort.segments[fort.gate_index if gate else fort.gate_index - 1]
	var center := fort.center(section)
	var at := center - Vector2(48, 0)
	var unit := world.spawn_squad(&"militia", 0, at, Vector2.RIGHT, 1).members[0]
	var near := (
		world.spawn_squad(&"militia", 1, center + Vector2(48, 0), Vector2.LEFT, 1).members[0]
	)
	var far := world.spawn_squad(&"militia", 1, at + Vector2(0, 122), Vector2.LEFT, 1).members[0]
	assert_true(unit.pos.distance_to(near.pos) < unit.pos.distance_to(far.pos))
	for turn in 4 if gate else 2:
		if gate:
			if turn == 1:
				siege.set_gate(world, SiegeCommand.Action.OPEN_GATE)
			elif turn == 2:
				siege.set_gate(world, SiegeCommand.Action.LOWER_GRATE)
			elif turn == 3:
				siege.set_gate(world, SiegeCommand.Action.RAISE_GRATE)
		elif turn == 1:
			siege.damage_wall(world, section, section.hp)
		var opened := turn % 2 == 1
		var label := ("gate" if gate else "breach") + str(turn)
		assert_eq(section.passable(), opened, label)
		_pick(world, unit, near if opened else far, label)
		var answer := siege.unit_step(unit, near.pos)
		var clear := Combat.shot_clear(world, unit, near)
		assert_eq(answer == near.pos, opened, label)
		assert_eq(clear, opened, label)
		_trace.append(["step+fire", unit.id, near.id, near.pos, answer, clear])
	_accumulate(world)


func _break_during_squad(db: GameDB, corrupt: bool = false) -> void:
	var world := _fixture(db)
	var fort := world.siege.fortress
	var section := fort.segments[fort.gate_index - 1]
	var center := fort.center(section)
	var squad := world.spawn_squad(&"militia", 1, center + Vector2(48, 0), Vector2.LEFT, 2)
	var defender := world.spawn_squad(&"militia", 0, center - Vector2(48, 0), Vector2.RIGHT, 1)
	var first := squad.members[0]
	var next := squad.members[1]
	var target := defender.members[0]
	squad.mode = SimSquad.Mode.ENGAGE
	world.siege.damage_wall(world, section, section.hp - 1)
	assert_false(world.siege.melee_possible(next, target))
	var old := world.soldier_batch
	if corrupt:
		SoldierBatch.retire(world)
		var context := world.siege_soldiers
		if context == null:
			fail("missing opt-in context")
			return
		# First packet must hand the wall strike to GDScript. Poison the
		# resumed reply: a restart at zero would duplicate the first action.
		var real := context._step
		context._step = func(
			input: PackedFloat64Array, start: int, balance: bool, east: bool, slack: float
		) -> PackedFloat64Array:
			if start == 0:
				return real.call(input, start, balance, east, slack)
			return PackedFloat64Array([start + 1, 0, 1])  # truncated body
	var request := _begin(world, "one pass: breach then retarget", first, 0.0)
	assert_true(SquadCadence.soldiers(world, squad, _query, false))
	assert_eq(section.hp, 0)
	assert_eq(first.target_id, -1)
	assert_eq(first.cooldown_ticks, first.def.attack_interval_ticks)
	assert_true(world.siege.melee_possible(next, target))
	assert_eq(next.target_id, target.id)
	assert_eq(next.cooldown_ticks, 0)
	assert_true(next.pos.x < next.prev_pos.x)
	assert_eq(world.events.size(), 1, "the breach must not be applied twice")
	assert_eq(world.events[0].source_id, first.id)
	assert_true(world.soldier_batch == null)
	if old != null:
		assert_eq(old.stepped, 0, "field kernel must retire without taking any row")
	if corrupt:
		assert_true(world.grid.target_mirror == null)
		assert_eq(world.siege_soldiers.counters()["rejected_packets"], 1)
		assert_eq(world.siege_soldiers.counters()["accepted_rows"], 0)
	_trace.append([request, next.target_id, Snapshot.capture(world)])


func _priorities(db: GameDB) -> void:
	var world := _fixture(db)
	var unit := world.spawn_squad(&"militia", 0, Vector2(416, 300), Vector2.RIGHT, 1).members[0]
	# Lower ID in the later spatial cell, not the first body visited.
	var low := world.spawn_squad(&"militia", 1, Vector2(480, 300), Vector2.LEFT, 1).members[0]
	var high := world.spawn_squad(&"militia", 1, Vector2(352, 300), Vector2.RIGHT, 1).members[0]
	_pick(world, unit, low, "tie")
	low.z = world.siege.fortress.height
	_pick(world, unit, high, "other elevation")
	high.z = low.z
	_pick(world, unit, null, "none")
	unit.z = low.z
	_pick(world, unit, low, "same elevation")
	low.z = 0.0
	high.z = 0.0
	unit.z = 0.0
	var sap := world.spawn_squad(&"saboteur", 1, Vector2(511, 300), Vector2.LEFT, 1).members[0]
	_pick(world, unit, low, "no bonus")
	world.morale = BattleMorale.new()
	_pick(world, unit, sap, "priority")
	sap.state = SimUnit.State.DEAD
	_pick(world, unit, low, "death before compaction")
	_accumulate(world)


func _focus(db: GameDB) -> void:
	var world := _fixture(db)
	var fort := world.siege.fortress
	var center := fort.center(fort.segments[fort.gate_index])
	var archers := world.spawn_squad(&"archer", 0, center - Vector2(60, 0), Vector2.RIGHT, 1)
	var shooter := archers.members[0]
	var enemy := world.spawn_squad(&"militia", 1, center + Vector2(50, 0), Vector2.LEFT, 2)
	var first := enemy.members[0]
	var second := enemy.members[1]
	second.pos = center + Vector2(90, 0)
	world.grid.move(second)
	second.z = fort.height
	world.spawn_squad(&"militia", 1, shooter.pos + Vector2(0, 18), Vector2.LEFT, 1)
	archers.order = SimSquad.Order.ATTACK
	archers.order_target_id = enemy.id
	for balance: bool in [true, false]:
		world.army_balance = balance
		shooter.target_id = first.id
		var request := _begin(world, "focus", shooter, INF)
		var result := UnitAI._target(world, shooter, archers, _query, true)
		var expected := second if balance else first
		assert_eq(result, expected, "ordered target and legacy shot rules")
		assert_eq(shooter.target_id, expected.id)
		_trace.append([request, shooter.target_id, Snapshot.capture(world)])


func _accumulate(world: SimWorld) -> void:
	var mirror := world.grid.target_mirror
	if mirror != null and mirror.searches:
		_calls += mirror.calls
		_fallbacks += mirror.fallbacks


func _run(db: GameDB, native: bool) -> PackedByteArray:
	var old := TargetMirror.enabled
	var bridge := NativeBridge.enabled
	var verify := TargetMirror.verify
	NativeBridge.enabled = native
	TargetMirror.enabled = native
	TargetMirror.verify = false  # verify returns reference on a wrong answer
	_trace.clear()
	_calls = 0
	_fallbacks = 0
	_passage(db, true)
	_passage(db, false)
	_priorities(db)
	_focus(db)
	_break_during_squad(db)
	TargetMirror.enabled = old
	NativeBridge.enabled = bridge
	TargetMirror.verify = verify
	return var_to_bytes(["fighter-queries-v1", Snapshot.FIELDS, _trace])


func test_requests_match_bitwise_across_same_tick_mutations() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var reference := _run(db, false)
	assert_eq(_calls + _fallbacks, 0)
	assert_eq(_trace.size(), 22)
	if NativeBridge.enabled and ClassDB.class_exists(TargetMirror.CLASS):
		var result := _run(db, true)
		assert_true(result == reference, "raw request, answer, RNG or state differs")
		assert_true(_calls > 0)
		assert_eq(_calls + _fallbacks, 13, "each grid query accounted for")
	# Optional diagnostic artifact outside the project. CI never writes to a shared path.
	var path := OS.get_environment("BLACKDAY_FIGHTER_TRACE")
	if not path.is_empty():
		if FileAccess.file_exists(path):
			fail("Refusing to overwrite trace")
			return
		var stream := FileAccess.open(path, FileAccess.WRITE)
		if stream == null:
			fail("Cannot create fighter trace")
			return
		stream.store_buffer(reference)
		stream.close()
		assert_true(FileAccess.get_file_as_bytes(path) == reference)


func test_retired_mirror_cannot_turn_failure_into_no_target() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var old := TargetMirror.enabled
	TargetMirror.enabled = true
	var world := _fixture(GameDB.load_default(SimWorld.TICK_RATE))
	TargetMirror.enabled = old
	var unit := world.spawn_squad(&"militia", 0, Vector2(400, 300), Vector2.RIGHT, 1).members[0]
	var enemy := world.spawn_squad(&"militia", 1, Vector2(450, 300), Vector2.LEFT, 1).members[0]
	var mirror := world.grid.target_mirror
	assert_true(mirror != null)
	mirror._kernel = null  # the terminal condition of a rejected sync
	_pick(world, unit, enemy, "retired mirror")
	assert_eq(mirror.calls, 0)
	assert_eq(mirror.fallbacks, 1)


## Unlike the direct probes, these requests all go through the dispatch used by a
## real squad. Reuse the context, not a rebuilt mirror, across the gate mutation.
func _squad_pass(db: GameDB, candidate: bool) -> PackedByteArray:
	var old := SiegeSoldiers.enabled
	var old_search := TargetMirror.enabled
	TargetMirror.enabled = false
	SiegeSoldiers.enabled = candidate
	_trace.clear()
	var world := _fixture(db)
	var fort := world.siege.fortress
	var center := fort.center(fort.segments[fort.gate_index])
	var origin := center - Vector2(48, 0)
	var squad := world.spawn_squad(&"militia", 0, origin, Vector2.RIGHT, 1)
	var unit := squad.members[0]
	var near := (
		world.spawn_squad(&"militia", 1, center + Vector2(48, 0), Vector2.LEFT, 1).members[0]
	)
	var far := (
		world.spawn_squad(&"militia", 1, origin + Vector2(0, 104), Vector2.LEFT, 1).members[0]
	)
	squad.mode = SimSquad.Mode.ENGAGE
	unit.retarget_phase = 0
	assert_true(squad.members.size() == 1)
	for turn in 3:
		if turn == 1:
			world.siege.set_gate(world, SiegeCommand.Action.OPEN_GATE)
		elif turn == 2:
			world.siege.set_gate(world, SiegeCommand.Action.LOWER_GRATE)
		var request := _begin(world, "ordered gate change " + str(turn), unit, 0.0)
		assert_true(SquadCadence.soldiers(world, squad, _query, false))
		assert_eq(unit.target_id, near.id if turn == 1 else far.id)
		_trace.append([request, unit.target_id, Snapshot.capture(world)])
	if candidate and NativeBridge.enabled and NativeBridge.available():
		assert_true(world.siege_soldiers != null, "native soldier path never initialized")
		if world.siege_soldiers != null:
			var stats := world.siege_soldiers.counters()
			assert_true(
				DataConvert.to_int(stats.get("accepted_target")) > 0, "no native target committed"
			)
			assert_true(
				DataConvert.to_int(stats.get("accepted_movement")) > 0,
				"no native movement committed"
			)
	else:
		assert_true(world.siege_soldiers == null, "reference took the opt-in path")
	_break_during_squad(db)
	SiegeSoldiers.enabled = old
	TargetMirror.enabled = old_search
	return var_to_bytes(_trace)


func test_same_pass_on_the_real_dispatch_and_fallback() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var reference := _squad_pass(db, false)
	var result := _squad_pass(db, true)
	assert_true(result == reference, "squad path changed a raw request, answer or effect")


func test_bad_suffix_retires_mirror_without_repeating_first_blow() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var previous := SiegeSoldiers.enabled
	SiegeSoldiers.enabled = false
	_trace.clear()
	_break_during_squad(db)
	var reference := var_to_bytes(_trace)
	SiegeSoldiers.enabled = true
	_trace.clear()
	_break_during_squad(db, true)
	SiegeSoldiers.enabled = previous
	assert_true(reference == var_to_bytes(_trace), "bad suffix changed a committed effect")


# When a shooter hands off to GDScript, a resumed suffix must not clear his dirty
# cooldown. On the next pass a stale mirror used to leave reload at 28, not 27.
func _shoot_twice(db: GameDB, candidate: bool) -> PackedByteArray:
	var old := SiegeSoldiers.enabled
	SiegeSoldiers.enabled = candidate
	var world := _fixture(db)
	var squad := world.spawn_squad(&"archer", 0, Vector2(450, 300), Vector2.RIGHT, 2)
	var target := world.spawn_squad(&"militia", 1, Vector2(570, 300), Vector2.LEFT, 1)
	var first := squad.members[0]
	squad.mode = SimSquad.Mode.ENGAGE
	squad.target_squad_id = target.id
	first.retarget_phase = 0
	squad.members[1].cooldown_ticks = 12
	assert_true(SquadCadence.soldiers(world, squad, _query, false))
	var reload := first.cooldown_ticks
	assert_true(reload > 1)
	assert_eq(world.projectiles.active.size(), 1)
	assert_eq(first.target_id, target.members[0].id)
	var a := Snapshot.capture(world)
	world.tick += 1
	world.unit_passes += 1
	assert_true(SquadCadence.soldiers(world, squad, _query, false))
	assert_eq(first.cooldown_ticks, reload - 1)
	assert_eq(world.projectiles.active.size(), 1)
	assert_eq(first.target_id, target.members[0].id)
	SiegeSoldiers.enabled = old
	return var_to_bytes([a, Snapshot.capture(world)])


func test_shooter_keeps_target_and_reload_across_a_resumed_suffix() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var reference := _shoot_twice(db, false)
	assert_true(_shoot_twice(db, true) == reference)
