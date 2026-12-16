extends TestCase
## Ordinary campaign construction/posting, not an invented roster or owner-trigger override.


func _archer_id(state: CampaignState) -> int:
	for row in state.roster:
		if str(row["kind"]) == "archer":
			return DataConvert.to_int(row["id"])
	return -1


func _posted(db: GameDB, west: bool) -> void:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	var archers := _archer_id(state)
	assert_true(archers > 0)
	var pristine := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := pristine.siege.fortress
	var x := wall.ring.rear_x - 280.0 if west else wall.x + 480.0
	var point := Vector2(x, pristine.bounds.position.y + 210.0)
	assert_eq(
		CampaignFort.change(state, db, SiegeCommand.Action.BUILD_WALL, -1, &"along", -1, point),
		""
	)
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var built := preview.siege.works.wall_at(point)
	assert_true(built != null)
	if not built:
		return
	var module := FieldRamparts.first_module(built)
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([archers]), point, module), "")
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var squad := world.get_squad(world.supplies.deployment[archers])
	assert_true(squad != null and squad.occupies_wall(module))
	if squad == null or not squad.occupies_wall(module):
		return
	assert_empty(world.validate())
	var works := world.siege.works
	wall = world.siege.fortress
	var keep := wall.courtyard_bounds().get_center()
	var enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	var reference := FieldRamparts.new(works)
	for k in FieldRamparts.MODULES:
		reference.segment(module + k)
	NativeBridge.enabled = enabled
	var native := FieldRamparts.native_modules(works, keep)
	if enabled and ClassDB.class_exists(&"NativeSiegeSession"):
		if ClassDB.class_has_method(&"NativeSiegeSession", &"field_rampart_version"):
			assert_eq(native.size(), FieldRamparts.MODULES * FieldRamparts.MODULE_ROW)
	if not native.is_empty():
		for k in FieldRamparts.MODULES:
			var index := module + k
			var at := k * FieldRamparts.MODULE_ROW
			var expected := reference.segment(index)
			assert_eq(native[at], float(index))
			assert_eq(Vector2(native[at + 1], native[at + 2]), expected.band)
			assert_eq(Vector2(native[at + 3], native[at + 4]), reference.outward(expected))
			assert_eq(reference.outward(expected), Vector2.LEFT if west else Vector2.RIGHT)
	assert_true(SiegeSession.start_defense(world, 818) == null, "field simulation not yet admitted")
	if enabled and ClassDB.class_exists(&"NativeSiegeSession"):
		if ClassDB.class_has_method(&"NativeSiegeSession", &"field_rampart_owner_version"):
			var candidate := SiegeSession.start_field_rampart_trial(world, 820)
			assert_true(candidate != null, "read-only native import of the same legal field post")
			if candidate != null:
				var checked := preload("res://src/core/siege_checked_state.gd").new()
				assert_true(candidate.snapshot() == checked.capture(world, 820))
				assert_false(
					candidate.step(PackedInt64Array([SiegeSession.Command.OPEN, 1])),
					"the short candidate must never accept unqualified player commands"
				)
			_check_live(db, state, replay, west, squad.id, module)
	assert_eq(world.cpp_ticks, 0)
	var save_path := "user://field-rampart-raven-%d.json" % int(west)
	assert_eq(BattleSave.write(world, replay, 1, "raven_keep", "", save_path), OK)
	var saved := BattleSave.read(save_path)
	BattleSave.remove(save_path)
	assert_true(saved != null)
	if saved != null:
		var loaded := BattleSetup.from_replay(db, saved.replay)
		assert_true(saved.fast_forward(loaded))
		var loaded_post := loaded.get_squad(loaded.supplies.deployment[archers])
		assert_true(loaded_post != null and loaded_post.occupies_wall(module))
	var health := squad.members[0].hp
	built = works.wall_at(point)
	assert_true(built != null)
	if built == null:
		return
	works.damage_wall(world, built, built.hp)
	assert_eq(wall.segment(module), null)
	assert_eq(squad.wall_section, -1)
	assert_eq(squad.members[0].z, 0.0)
	assert_true(squad.members[0].hp < health)
	assert_empty(world.validate())


func test_real_raven_preparation_field_modules_and_fall_on_both_flanks() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_posted(db, false)
	_posted(db, true)


func _check_live(
	db: GameDB, state: CampaignState, replay: Replay, west: bool, squad: int, module: int
) -> void:
	var gen := 831 if west else 830
	var live := preload("res://src/core/siege_live.gd").new()
	var world := BattleSetup.from_replay(db, replay)
	assert_true(live.open_field_rampart_trial(world, state, gen))
	if world.cpp_generation != gen:
		return
	var reference := BattleSetup.from_replay(db, replay)
	var checked := preload("res://src/core/siege_checked_state.gd").new()
	var messages: Array[SimEvent] = []
	var enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	for tick in range(1, 21):
		if tick == 3:
			# A legal click on the other already-held module must be an exact no-op.
			var order := SiegeCommand.create(tick, SiegeCommand.Action.MOUNT, module + 1, [squad])
			var expected_order := SiegeCommand.create(
				tick, SiegeCommand.Action.MOUNT, module + 1, [squad]
			)
			assert_true(reference.queue_command(expected_order))
			assert_true(live.queue(world, order))
			replay.record(order)
		reference.step()
		var advanced := live.advance(world)
		assert_true(advanced, "the debug owner must step, not fall back")
		if not advanced:
			break
		assert_true(live.present(world, messages))
		assert_eq(world.cpp_ticks, tick)
		assert_true(live.owner.snapshot() == checked.capture(reference, gen), "tick %d" % tick)
		messages.clear()
	NativeBridge.enabled = enabled
	var path := "user://native-field-rampart-prefix-%d.json" % gen
	assert_eq(BattleSave.write(world, replay, 1, "", "", path), OK)
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null)
	if saved == null:
		return
	var restored := BattleSetup.from_replay(db, saved.replay)
	var restore := preload("res://src/core/siege_live.gd").new()
	assert_true(restore.open_field_rampart_trial(restored, state, gen + 10))
	if restored.cpp_generation != gen + 10:
		return
	assert_true(
		restore.restore(restored, saved.tick, BattleWitness.taken_orders(saved.replay), saved.checksum)
	)
	assert_eq(restored.cpp_ticks, saved.tick)



func test_malformed_wall_offer_cannot_arm_the_native_owner() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(&"NativeSiegeSession"):
		return
	if not ClassDB.class_has_method(&"NativeSiegeSession", &"field_rampart_owner_version"):
		return
	var kernel := ClassDB.instantiate(&"NativeSiegeSession") as RefCounted
	assert_true(kernel != null)
	if kernel == null:
		return
	var packet := PackedFloat64Array(
		[1, 1, 80, 1, 0.25, 1, 900, 200, 880, 140, 40, 120, 0, 520, 520, 1]
	)
	var wrong_hp := packet.duplicate()
	wrong_hp[13] = 521
	assert_false(kernel.call(&"offer_field_ramparts", 858, wrong_hp) == true)
	var wrong_geometry := packet.duplicate()
	wrong_geometry[10] = INF
	assert_false(kernel.call(&"offer_field_ramparts", 858, wrong_geometry) == true)
	assert_false(kernel.call(&"offer_field_ramparts", 858, PackedFloat64Array([1])) == true)
	assert_true(kernel.call(&"offer_field_ramparts", 858, packet) == true)
	assert_false(kernel.call(&"offer_field_ramparts", 859, packet) == true)
