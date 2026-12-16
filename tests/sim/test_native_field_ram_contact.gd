extends TestCase
## One actual authored Raven wave, one lawful player field wall, no synthetic engines.
const Live = preload("res://src/core/siege_live.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")

func _initial_ram(db: GameDB) -> int:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	if not CampaignBattle.begin(state, false):
		return -1
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.step()
	for machine in world.siege.machines:
		if machine.profile.id == &"ram":
			return machine.target_section
	return -1


func _prepared(db: GameDB, lane: int) -> CampaignState:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var fortress := preview.siege.fortress
	var section := fortress.segment(lane)
	if section == null:
		return null
	var works := preview.siege.works
	# The inner face clears the keep by >60 px, but its 18 px movement padding
	# overlaps the ram's work point (reach 50). Try only placement legality here.
	var margin := FieldWorks.WALL_CLEARANCE_OUTSIDE + 2.0
	var thickness := works.catalog.number("field_wall_thickness")
	var center := fortress.face(section, 1, margin + thickness * 0.5)
	var chosen := Vector2.INF
	for lateral: float in [0.0, -16.0, 16.0, -32.0, 32.0]:
		var point := center + Vector2(0.0, lateral)
		if CampaignFort.change(
			state, db, SiegeCommand.Action.BUILD_WALL, -1, &"along", -1, point
		).is_empty():
			chosen = point
			break
	if not chosen.is_finite():
		return null
	preview = BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.works.wall_at(chosen)
	if wall == null:
		return null
	var id := -1
	for row in state.roster:
		if str(row["kind"]) == "archer":
			id = DataConvert.to_int(row["id"])
			break
	if (
		id < 0
		or not CampaignDeployment.post(
			state, db, PackedInt32Array([id]), chosen, FieldRamparts.first_module(wall)
		).is_empty()
		or not CampaignBattle.begin(state, false)
	):
		return null
	return state


func _ram_blow(reference: SimWorld, wall_rect: Rect2, lane: int) -> bool:
	for machine in reference.siege.machines:
		if (
			machine.profile.id == &"ram"
			and machine.target_section == lane
			and machine.state == SiegeMachine.State.APPROACH
			and machine.moved_at == reference.tick
			and machine.ready_at == reference.tick + machine.profile.period
			and wall_rect.grow(EngineRoute.RADIUS + EngineRoute.CONTACT).has_point(machine.pos)
		):
			return true
	return false


func test_legal_ram_impact_field_fall_and_signed_checkpoint() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(&"NativeSiegeSession"):
		return
	if not ClassDB.class_has_method(&"NativeSiegeSession", &"field_rampart_owner_version"):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var lane := _initial_ram(db)
	assert_true(lane >= 0, "the original Raven wave must supply a real covered ram")
	if lane < 0:
		return
	var state := _prepared(db, lane)
	assert_true(state != null, "a legal wall must obstruct the ram's work point")
	if state == null:
		return
	var replay := CampaignBattle.scenario(state, db)
	var reference := BattleSetup.from_replay(db, replay)
	var world := BattleSetup.from_replay(db, replay)
	var live := Live.new()
	assert_true(live.open_field_rampart_trial(world, state, 844))
	if world.cpp_generation != 844:
		return
	var works := reference.siege.works
	var field := works.walls[0]
	var footprint := works.wall_rect(field)
	var module := FieldRamparts.first_module(field)
	var defender: SimSquad
	for candidate in reference.squads:
		if candidate.occupies_wall(module):
			defender = candidate
			break
	assert_true(defender != null, "the battle starts with the selected archers on the wall")
	if defender == null:
		return
	var messages: Array[SimEvent] = []
	var previous_hp := field.hp
	var first_ram_hit := -1
	var collapse := -1
	var signed: BattleSave
	var save_path := "user://native-raven-field-contact.json"
	var previous_native := NativeBridge.enabled
	NativeBridge.enabled = false
	var witness := Checked.new()
	for tick in range(1, world.siege.assault_end + 1):
		reference.step()
		if not live.advance(world) or not live.present(world, messages):
			fail("Native field owner refused tick %d" % tick)
			break
		if live.owner.snapshot() != witness.capture(reference, 844):
			fail("Native field owner first diverged at tick %d" % tick)
			break
		assert_eq(world.cpp_ticks, tick)
		if field.hp < previous_hp and first_ram_hit < 0 and _ram_blow(reference, footprint, lane):
			first_ram_hit = tick
			assert_eq(BattleSave.write(world, replay, 1, "", "", save_path), OK)
			signed = BattleSave.read(save_path)
			BattleSave.remove(save_path)
		if field.hp == 0:
			collapse = tick
			assert_eq(defender.wall_section, -1)
			assert_true(defender.members.all(func(u: SimUnit) -> bool: return u.z == 0.0))
			assert_eq(world.siege.fortress.segment(module), null)
			assert_true(world.siege.works.walls.is_empty())
			assert_false(world.siege.works.solids().has(footprint))
			assert_eq(world.siege.warning_log.count("A field wall was torn down"), 1)
			break
		previous_hp = field.hp
		messages.clear()
	NativeBridge.enabled = previous_native
	assert_true(first_ram_hit > 0 and collapse >= first_ram_hit)
	assert_true(signed != null)
	if signed == null or collapse < first_ram_hit:
		return
	var restored := BattleSetup.from_replay(db, signed.replay)
	var resume := Live.new()
	assert_true(resume.open_field_rampart_trial(restored, state, 845))
	if restored.cpp_generation != 845:
		return
	assert_true(
		resume.restore(restored, signed.tick, BattleWitness.taken_orders(signed.replay), signed.checksum)
	)
	for tick in range(restored.tick + 1, collapse + 1):
		if not resume.advance(restored) or not resume.present(restored, messages):
			fail("Restored field owner refused tick %d" % tick)
			return
	assert_eq(restored.cpp_ticks, collapse)
	assert_true(restored.siege.works.walls.is_empty())
	assert_true(resume.owner.snapshot() == witness.capture(reference, 845))
