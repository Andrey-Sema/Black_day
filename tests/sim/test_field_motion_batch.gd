extends TestCase


func _available() -> bool:
	if not NativeBridge.enabled or not NativeBridge.available():
		return false
	var kernel: Object = ClassDB.instantiate(NativeBridge.CLASS)
	return kernel.has_method(&"field_motion_version")


func _world(enabled: bool, native: bool, bounds: Rect2 = BattleSetup.FIELD) -> SimWorld:
	var previous := FieldMotionBatch.enabled
	var old_native := NativeBridge.enabled
	FieldMotionBatch.enabled = enabled
	NativeBridge.enabled = native
	var world := SimWorld.new(GameDB.load_default(SimWorld.TICK_RATE), 71, bounds)
	FieldMotionBatch.enabled = previous
	NativeBridge.enabled = old_native
	return world


func _army(world: SimWorld) -> void:
	for i in 3:
		world.spawn_squad(&"swordsman", 0, Vector2(1320, 180 + i * 80), Vector2.RIGHT)
		world.spawn_squad(&"gendarme", 0, Vector2(1260, 230 + i * 80), Vector2.RIGHT)
		world.spawn_squad(&"pikeman", 1, Vector2(1620, 180 + i * 80), Vector2.LEFT)
		world.spawn_squad(&"archer", 1, Vector2(1680, 230 + i * 80), Vector2.LEFT)
	world.set_team_advance(0, 1.0)
	world.set_team_advance(1, -1.0)


func test_field_matches_reference_through_deaths_and_reinforcement() -> void:
	if not _available():
		return
	var native := _world(true, true)
	var reference := _world(false, false)
	if native.native == null or native.native.field_motion == null:
		fail("requested experimental native batch is missing")
		return
	var batch := native.native.field_motion
	_army(native)
	_army(reference)
	var joined := 0
	for i in 180:
		if i == 90:
			for world: SimWorld in [native, reference]:
				world.spawn_squad(&"swordsman", 0, Vector2(1100, 330), Vector2.RIGHT)
				world.spawn_squad(&"pikeman", 1, Vector2(1750, 290), Vector2.LEFT)
			joined = native.units.size()
		native.step()
		reference.step()
		if not _check(native, reference):
			return
	assert_eq(batch.calls, 180, "no fallback hidden by matching final checksum")
	assert_true(native.units.size() < joined, "fixture exercised dead-unit compaction")
	assert_empty(native.validate())


func test_batch_keeps_clamp_and_coincident_id_tie() -> void:
	if not _available():
		return
	var bounds := Rect2(0, 0, 20, 20)
	var native := _world(true, true, bounds)
	var reference := _world(false, false, bounds)
	for world: SimWorld in [native, reference]:
		world.spawn_squad(&"gendarme", 0, Vector2(0, 0), Vector2.RIGHT, 1)
		world.spawn_squad(&"gendarme", 1, Vector2(0, 0), Vector2.RIGHT, 1)
		world.spawn_squad(&"gendarme", 1, Vector2(2, 0), Vector2.RIGHT, 1)
		world.spawn_squad(&"refugees", 0, Vector2(0, 0), Vector2.RIGHT, 1)
	# Single-member squad setup is deterministic, but moving to a single corner ensures
	# simultaneous contacts at zero distance and pushes worsening a boundary clamp.
	for world: SimWorld in [native, reference]:
		for unit in world.units:
			unit.pos = Vector2.ZERO
			world.grid.move(unit)
		_settle(world)
	assert_eq(native.native.field_motion.calls, 1)
	assert_true(_check(native, reference))
	assert_eq(native.units[0].shoved.y, 0.0, "coincident contact is horizontal")
	assert_eq(native.units[0].shoved.length_squared() > 0.0, true, "contact happened")
	assert_eq(native.units[0].pos, Vector2.ZERO, "westward push was clamped")
	assert_eq(native.units[3].shoved, Vector2.ZERO, "civilians are not pushed")


func test_invalid_batch_restores_last_valid_history_before_fallback() -> void:
	if not _available():
		return
	var native := _world(true, true)
	var reference := _world(false, false)
	for world: SimWorld in [native, reference]:
		world.spawn_squad(&"gendarme", 0, Vector2(510, 300), Vector2.RIGHT, 1)
		world.spawn_squad(&"gendarme", 1, Vector2(510, 300), Vector2.RIGHT, 1)
		_settle(world)
	assert_eq(native.native.field_motion.calls, 1)
	assert_true(_check(native, reference))
	assert_true(reference.units[0].push_carry != Vector2.ZERO, "nonzero history to restore")
	# A deliberately invalid native counter must not leave a partially published phase.
	native.units[1].run_ticks = -9
	reference.units[1].run_ticks = -9
	_settle(native)
	_settle(reference)
	assert_eq(native.native.field_motion.calls, 1)
	assert_true(native.diagnostics.size() > 0, "native rejection actually occurred")
	assert_true(_check(native, reference))
	_settle(native)
	_settle(reference)
	assert_true(_check(native, reference))


func test_disabled_library_keeps_original_field_without_an_adapter() -> void:
	var world := _world(true, false)
	assert_true(world.native == null)
	_army(world)
	for i in 30:
		world.step()
	assert_empty(world.validate())


func test_siege_remains_on_original_wall_path() -> void:
	if not _available():
		return
	var world := _world(true, true)
	SiegeSetup.install(world, false)
	_army(world)
	world.step()
	assert_eq(world.native.field_motion.calls, 0, "siege movement must use wall geometry")
	assert_empty(world.validate())


func test_native_target_mirror_still_uses_original_phase() -> void:
	if not _available() or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var previous := TargetMirror.enabled
	TargetMirror.enabled = true
	var world := _world(true, true)
	TargetMirror.enabled = previous
	_army(world)
	assert_true(world.grid.target_mirror != null)
	world.step()
	assert_eq(world.native.field_motion.calls, 0, "do not interfere with native target mirror")
	assert_empty(world.validate())


func test_empty_phase_can_add_entities_on_next_tick() -> void:
	if not _available():
		return
	var native := _world(true, true)
	var reference := _world(false, false)
	native.step()
	reference.step()
	assert_eq(native.native.field_motion.calls, 1)
	assert_true(_check(native, reference))
	_army(native)
	_army(reference)
	native.step()
	reference.step()
	assert_eq(native.native.field_motion.calls, 2)
	assert_true(_check(native, reference))


func _settle(world: SimWorld) -> void:
	world.tick += 1
	for unit in world.units:
		unit.prev_pos = unit.pos
	var pushes: Array[Vector2] = []
	var query: Array[SimUnit] = []
	Movement.settle_bodies(world, pushes, query)


func _check(native: SimWorld, ref: SimWorld) -> bool:
	if native.checksum() != ref.checksum():
		fail("checksum mismatch at tick %d" % native.tick)
		return false
	var snapshot := native.native.field_motion.history_snapshot()
	var ids: PackedInt64Array = snapshot[0] if not snapshot.is_empty() else PackedInt64Array()
	var history: PackedVector2Array = (
		snapshot[1] if not snapshot.is_empty() else PackedVector2Array()
	)
	var row := 0
	for i in native.units.size():
		var a := native.units[i]
		var b := ref.units[i]
		var carry := a.push_carry
		var later := a.push_later
		var last := a.push_last
		if not snapshot.is_empty():
			while row < ids.size() and ids[row] < a.id:
				row += 1
			if row == ids.size() or ids[row] != a.id:
				fail("no native history for live id %d" % a.id)
				return false
			carry = history[3 * row]
			later = history[3 * row + 1]
			last = history[3 * row + 2]
		if (
			a.pos != b.pos
			or a.prev_pos != b.prev_pos
			or a.velocity != b.velocity
			or a.run_ticks != b.run_ticks
			or a.still_ticks != b.still_ticks
			or a.shoved != b.shoved
			or a.grid_cell != b.grid_cell
			or carry != b.push_carry
			or later != b.push_later
			or last != b.push_last
		):
			fail("exact settlement mismatch at tick %d for id %d" % [native.tick, a.id])
			return false
	return true
