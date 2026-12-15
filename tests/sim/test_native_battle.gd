extends TestCase
## Stage 3 must actually run on the opt-in world, not quietly agree through fallback.
const Snapshot = preload("res://tools/siege_baseline/snapshot.gd")


func _world(db: GameDB, enabled: bool) -> SimWorld:
	SiegeSoldiers.enabled = enabled
	SiegeSquads.enabled = enabled
	var world := SimWorld.new(db, 71, BattleSetup.FIELD)
	SiegeSetup.install(world, false)
	var wall := world.siege.fortress
	var gate := wall.center(wall.segments[wall.gate_index])
	var squad := world.spawn_squad(&"militia", 0, gate - Vector2(60, 0), Vector2.RIGHT)
	squad.order = SimSquad.Order.MOVE
	squad.order_point = gate + Vector2(84, 0)
	squad.order_facing = Vector2.RIGHT
	world.spawn_squad(&"archer", 1, gate + Vector2(240, 0), Vector2.LEFT)
	return world


func test_squads_match_each_tick_across_gate_and_doze() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var old := SiegeSquads.enabled
	var soldiers := SiegeSoldiers.enabled
	var reference := _world(db, false)
	var candidate := _world(db, true)
	for tick in 85:
		for world: SimWorld in [reference, candidate]:
			SiegeSoldiers.enabled = world == candidate
			SiegeSquads.enabled = world == candidate
			if tick == 8:
				world.siege.set_gate(world, SiegeCommand.Action.OPEN_GATE)
			if tick == 48:
				world.siege.set_gate(world, SiegeCommand.Action.LOWER_GRATE)
			if tick == 52:
				world.siege.set_gate(world, SiegeCommand.Action.RAISE_GRATE)
			world.step()
		var diff := Snapshot.difference(Snapshot.capture(reference), Snapshot.capture(candidate))
		assert_true(diff.is_empty(), "tick %d: %s" % [tick, str(diff)])
		if not diff.is_empty():
			break
	assert_true(reference.siege_squads == null)
	if NativeBridge.enabled and NativeBridge.available():
		var squads := candidate.siege_squads
		assert_true(squads != null)
		if squads != null:
			assert_eq(squads.rejected, 0)
			assert_true(squads.decisions > 0 and squads.schedules > 0 and squads.anchors > 0)
			assert_true(candidate.soldier_batch == null)
	else:
		assert_true(candidate.siege_squads == null)
	SiegeSquads.enabled = old
	SiegeSoldiers.enabled = soldiers


func test_sequence_lifetime_and_schedule_catch_up() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var battle: Object = ClassDB.instantiate(&"NativeBattle")
	assert_true(battle != null)
	if battle == null:
		return
	var rules := PackedFloat64Array([15, 30, 70, 0.4, 60, 20])
	assert_eq(battle.call(&"open_battle", 23, rules), true)
	assert_eq(battle.call(&"open_battle", 23, rules), false)
	var request := PackedInt64Array([23, 18, 1, 2, 101, 0, 4, 12, 8, 0, 7, 2, 10, 1])
	var answer: PackedInt64Array = battle.call(&"squad_schedule", request)
	assert_eq(answer, PackedInt64Array([1, 1, 4, 1]))
	# Refused input does not consume sequence numbers or rebind the captured ID.
	for change: Array in [[2, 1], [4, 111], [1, 13], [0, 25], [5, 3], [6, 0], [8, 25]]:
		var bad := request.duplicate()
		bad[2] = 2
		bad[change[0]] = change[1]
		var refused: PackedInt64Array = battle.call(&"squad_schedule", bad)
		assert_true(refused.is_empty())
	request[2] = 2
	request[5] = 1
	answer = battle.call(&"squad_schedule", request)
	assert_eq(answer, PackedInt64Array([2, 1, 3, 0]))
	request[2] = 3
	request[9] = 1
	answer = battle.call(&"squad_schedule", request)
	assert_eq(answer, PackedInt64Array([3, 0, 3, 0]))
	var no_map: PackedFloat64Array = battle.call(
		&"squad_anchor", PackedInt64Array([23, 18, 4, 2, 101]), PackedFloat64Array()
	)
	assert_true(no_map.is_empty())


func _sites(db: GameDB, enabled: bool) -> PackedByteArray:
	var world := _world(db, enabled)
	var wall := world.siege.fortress
	var center := wall.center(wall.segments[wall.gate_index])
	var self_squad := world.squads[0]
	var other := world.spawn_squad(&"militia", 0, center - Vector2(40, 0), Vector2.RIGHT)
	other.mode = SimSquad.Mode.HOLD
	if enabled:
		world.siege_squads = SiegeSquads.attach(world)
	var results := []
	for direction: float in [1.0, -1.0]:
		results.append(WaitingLine.along_wall(world, self_squad, other.anchor, direction))
		results.append(WaitingLine.behind(world, self_squad, other.anchor, direction))
	results.append(DefenderGround.find(world, self_squad, other.anchor))
	results.append(DefenderGround.find(world, self_squad, other.anchor, world.bounds))
	var bridge := world.siege_squads
	if enabled and NativeBridge.enabled and NativeBridge.available():
		assert_true(bridge != null)
		if bridge != null:
			assert_eq(bridge.queues, 4)
			assert_eq(bridge.landings, 2)
			var machine := SiegeMachine.new(
				99, db.siege.machines[&"ladder"], wall.gate_index, center
			)
			var entry := self_squad.anchor
			other.climb_machine = machine.id
			other.anchor = entry
			assert_eq(bridge.ladder(world, self_squad, machine, entry, Vector2.RIGHT, true)[1], 2.0)
			other.routed = true
			var first := bridge.ladder(world, self_squad, machine, entry, Vector2.RIGHT, true)
			assert_eq(first[1], 3.0)
			self_squad.climb_machine = machine.id
			self_squad.climb_at = int(first[4])
			world.tick = self_squad.climb_at
			assert_eq(bridge.ladder(world, self_squad, machine, entry, Vector2.RIGHT, true)[1], 4.0)
			assert_eq(bridge.ladders, 3)
			assert_eq(bridge.rejected, 0)
	return var_to_bytes(results)


func test_landing_order_clearance_and_ladder_reservation() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var saved := SiegeSquads.enabled
	var soldiers := SiegeSoldiers.enabled
	var a := _sites(db, false)
	var b := _sites(db, true)
	SiegeSquads.enabled = saved
	SiegeSoldiers.enabled = soldiers
	assert_true(a == b)
