extends TestCase


func _world(db: GameDB, use_native: bool) -> SimWorld:
	var old := TargetMirror.enabled
	TargetMirror.enabled = use_native
	var world := SimWorld.new(db, 71, BattleSetup.FIELD)
	TargetMirror.enabled = old
	return world


func test_dirty_rows_keep_live_targets_in_sync() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var world := _world(GameDB.load_default(SimWorld.TICK_RATE), true)
	assert_true(world.grid.target_mirror != null)
	var seeker := world.spawn_squad(&"militia", 0, Vector2(400, 300), Vector2.RIGHT, 1).members[0]
	var left := world.spawn_squad(&"militia", 1, Vector2(380, 300), Vector2.RIGHT, 1).members[0]
	var right := world.spawn_squad(&"militia", 1, Vector2(420, 300), Vector2.LEFT, 1).members[0]
	var query: Array[SimUnit] = []
	var mirror := world.grid.target_mirror
	assert_eq(mirror.find(world, seeker, 90.0), left.id, "same distance prefers lower id")
	right.pos = Vector2(402, 300)
	world.grid.move(right)
	assert_eq(mirror.find(world, seeker, 90.0), right.id, "same-tick move wins")
	right.state = SimUnit.State.DEAD
	assert_eq(mirror.find(world, seeker, 90.0), left.id, "death before compaction")
	right.state = SimUnit.State.IDLE
	assert_eq(mirror.find(world, seeker, 90.0), right.id, "live transition changes eligibility")
	world.grid.remove(right)
	assert_eq(mirror.find(world, seeker, 90.0), left.id, "removed row is gone")
	world.grid.insert(right)
	assert_eq(mirror.find(world, seeker, 90.0), right.id, "reinserted row is live")
	right.pos = Vector2(750, 300)
	world.grid.move(right)
	var picked := UnitAI._nearest_in_grid_reference(world, seeker, 90.0, query)
	assert_eq(mirror.find(world, seeker, 90.0), picked.id, "cell crossing")
	assert_eq(mirror.find(world, seeker, INF), TargetMirror.FALLBACK, "invalid native reach")


func test_native_targets_preserve_full_ticks_in_field_and_siege() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := {&"militia": 3, &"archer": 2, &"pikeman": 2, &"gendarme": 1}
	var siege := BattleSetup.commander_replay(23, AssaultDirector.Difficulty.VETERAN, 0)
	var old := TargetMirror.enabled
	TargetMirror.enabled = false
	var field_ref := BattleSetup.open_field(db, 103, army, army)
	var siege_ref := BattleSetup.from_replay(db, siege)
	TargetMirror.enabled = true
	var field_native := BattleSetup.open_field(db, 103, army, army)
	var siege_native := BattleSetup.from_replay(db, siege)
	TargetMirror.enabled = old
	_compare_ticks(field_native, field_ref)
	_compare_ticks(siege_native, siege_ref)


func _compare_ticks(native_world: SimWorld, reference: SimWorld) -> void:
	assert_true(native_world.grid.target_mirror != null)
	for i in 500:
		native_world.step()
		reference.step()
		if native_world.checksum() != reference.checksum():
			fail("native target replay differs at tick %d" % native_world.tick)
			return
	assert_true(native_world.grid.target_mirror.calls > 0, "C++ search really ran")


func test_native_sprite_column_contract_rejects_invalid_results() -> void:
	var valid: Array = [
		PackedInt32Array(),
		PackedVector2Array(),
		PackedVector2Array(),
		PackedFloat32Array(),
		PackedInt32Array(),
		PackedInt32Array(),
		PackedFloat32Array(),
		PackedFloat32Array(),
		PackedColorArray()
	]
	assert_true(SoldierArtNative.valid_columns(valid, 0))
	assert_false(SoldierArtNative.valid_columns(valid, 1))
	assert_false(SoldierArtNative.valid_columns([], 0))
	valid[0] = PackedFloat32Array()
	assert_false(SoldierArtNative.valid_columns(valid, 0))


func test_native_simd_preserves_dense_target_picks() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var old := TargetMirror.simd
	TargetMirror.simd = false
	var scalar := _world(db, true)
	TargetMirror.simd = true
	var vector := _world(db, true)
	TargetMirror.simd = old
	var query: Array[SimUnit] = []
	for world: SimWorld in [scalar, vector]:
		var fighter := world.spawn_squad(&"militia", 0, Vector2(390, 330), Vector2.RIGHT, 1)
		for i in 73:
			var pt := Vector2(402.0 + i % 7 * 0.375, 320.0 + i % 9 * 0.625)
			world.spawn_squad(&"militia", 1 if i % 3 != 0 else 2, pt, Vector2.LEFT, 1)
		for i in 40:
			var soldier := fighter.members[0]
			soldier.pos = Vector2(389.875 + i * 0.125, 329.75 - i * 0.0625)
			world.grid.move(soldier)
			var expected := UnitAI._nearest_in_grid_reference(world, soldier, 39.25, query)
			var id := expected.id if expected != null else -1
			assert_eq(world.grid.target_mirror.find(world, soldier, 39.25), id, "dense pick")


func test_separation_worker_modes_are_exact_and_adapt_to_density() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var kernel: Object = ClassDB.instantiate(NativeBridge.CLASS)
	if not kernel.has_method(&"set_execution"):
		return
	var positions := PackedVector2Array()
	var radii := PackedFloat64Array()
	var heights := PackedFloat64Array()
	var ids := PackedInt64Array()
	var flags := PackedByteArray()
	for i in 600:
		positions.append(Vector2(60.0 + i % 30 * 0.6, 18.0 + i / 30.0 * 0.5))
		radii.append(5.0)
		heights.append(0.0 if i % 3 != 0 else 2.0)
		ids.append(i)
		flags.append(NativeBridge.ALIVE | NativeBridge.LOOKS)
	var input := [positions, radii, heights, ids, flags, 5.0, 0.2, 8]
	var serial: PackedVector2Array = kernel.callv(&"separation_pushes", input)
	assert_eq(serial.size(), positions.size())
	kernel.call(&"set_execution", 1)
	for repeat in 4:
		var parallel: PackedVector2Array = kernel.callv(&"separation_pushes", input)
		assert_eq(parallel, serial)
	assert_eq(kernel.call(&"worker_count"), 2, "helper actually ran")
	kernel.call(&"set_execution", 2)
	var auto_result: PackedVector2Array = kernel.callv(&"separation_pushes", input)
	assert_eq(auto_result, serial)
	for i in positions.size():
		positions[i] = Vector2(i % 40 * 65.0, i / 40 * 65.0)
	input[0] = positions
	var dispersed: PackedVector2Array = kernel.callv(&"separation_pushes", input)
	assert_eq(dispersed.size(), positions.size())
	assert_eq(kernel.call(&"worker_count"), 1, "dispersed scene needs no helper")


func test_reference_cut_preserves_target_ties_and_saboteur_bonus() -> void:
	var world := _world(GameDB.load_default(SimWorld.TICK_RATE), false)
	var seeker := world.spawn_squad(&"militia", 0, Vector2(416, 300), Vector2.RIGHT, 1).members[0]
	# The lower id is in the later grid cell, rather than the first candidate visited.
	var lower := world.spawn_squad(&"militia", 1, Vector2(480, 300), Vector2.LEFT, 1).members[0]
	world.spawn_squad(&"militia", 1, Vector2(352, 300), Vector2.RIGHT, 1)
	var query: Array[SimUnit] = []
	assert_eq(UnitAI._nearest_in_grid_reference(world, seeker, 120.0, query), lower)
	var saboteur := world.spawn_squad(&"saboteur", 1, Vector2(511, 300), Vector2.LEFT, 1).members[0]
	assert_eq(UnitAI._nearest_in_grid_reference(world, seeker, 120.0, query), lower)
	world.morale = BattleMorale.new()
	assert_eq(UnitAI._nearest_in_grid_reference(world, seeker, 120.0, query), saboteur)


func test_dense_window_preserves_signed_crossings_and_slot_reuse() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var kernel: Object = ClassDB.instantiate(TargetMirror.CLASS)
	assert_true(kernel.has_method(&"configure_window"), "prototype extension loaded")
	if not kernel.has_method(&"configure_window"):
		return
	assert_false(DataConvert.to_bool(kernel.call(&"configure_window", -1, -1, 2, 2)))
	assert_true(DataConvert.to_bool(kernel.call(&"configure", 64.0)))
	assert_false(DataConvert.to_bool(kernel.call(&"configure_window", -1, -1, 65536, 2)))
	assert_false(DataConvert.to_bool(kernel.call(&"configure_window", -1, -1, 0, 2)))
	assert_true(DataConvert.to_bool(kernel.call(&"configure_window", -1, -1, 2, 2)))
	assert_true(_sync_one(kernel, 4, Vector2(-64, -64), 1, 3))
	assert_true(_sync_one(kernel, 2, Vector2(64, 64), 2, 3))
	assert_false(
		DataConvert.to_bool(kernel.call(&"configure_window", -1, -1, 3, 3)),
		"live rows are never reindexed"
	)
	assert_eq(_nearest(kernel, Vector2(-64, -64)), 4)
	assert_eq(_nearest(kernel, Vector2(64, 64)), 2, "outside rectangle remains indexed")
	assert_true(DataConvert.to_bool(kernel.call(&"move_body", 4, Vector2(-65, -65))))
	assert_eq(_nearest(kernel, Vector2(-65, -65)), 4, "negative in-to-out boundary")
	assert_true(DataConvert.to_bool(kernel.call(&"move_body", 2, Vector2(63, 63))))
	assert_eq(_nearest(kernel, Vector2(63, 63)), 2, "positive out-to-in boundary")
	assert_true(_sync_one(kernel, 2, Vector2(63, 63), 2, 0))
	assert_eq(_nearest(kernel, Vector2(63, 63)), -1, "last row in dense cell removed")
	assert_true(_sync_one(kernel, 1, Vector2(0, 0), 1, 3))
	assert_eq(_nearest(kernel, Vector2(0, 0)), 1, "slot recycled for a different generation")
	assert_true(DataConvert.to_bool(kernel.call(&"move_body", 4, Vector2(0, 0))))
	assert_eq(_nearest(kernel, Vector2(0, 0)), 1, "lower ID still breaks ties")


func _sync_one(kernel: Object, id: int, pos: Vector2, team: int, flags: int) -> bool:
	var synced: bool = kernel.call(
		&"sync",
		PackedInt64Array([id]),
		PackedVector2Array([pos]),
		PackedFloat64Array([0.0]),
		PackedFloat64Array([0.0]),
		PackedInt64Array([team]),
		PackedByteArray([flags])
	)
	return synced


func _nearest(kernel: Object, at: Vector2) -> int:
	var picked: int = kernel.call(&"nearest", at, 0.0, 8.0, 0.0, 0, false)
	return picked


func test_native_dense_window_matches_field_and_siege_ticks() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(TargetMirror.CLASS):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var army := {&"militia": 3, &"archer": 2, &"pikeman": 2, &"gendarme": 1}
	var replay := BattleSetup.commander_replay(23, AssaultDirector.Difficulty.VETERAN, 0)
	var old_enabled := TargetMirror.enabled
	var old_dense := TargetMirror.dense_window
	TargetMirror.enabled = false
	var field_ref := BattleSetup.open_field(db, 104, army, army)
	var siege_ref := BattleSetup.from_replay(db, replay)
	TargetMirror.enabled = true
	TargetMirror.dense_window = true
	var field_native := BattleSetup.open_field(db, 104, army, army)
	var siege_native := BattleSetup.from_replay(db, replay)
	TargetMirror.enabled = old_enabled
	TargetMirror.dense_window = old_dense
	assert_true(field_native.grid.target_mirror.dense_window_active, "field uses the direct table")
	assert_true(siege_native.grid.target_mirror.dense_window_active, "siege uses the direct table")
	_compare_ticks(field_native, field_ref)
	_compare_ticks(siege_native, siege_ref)
