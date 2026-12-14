extends TestCase
## StoryProfile's unmodified first defense. No staging army, fake map, scripted
## wave, overridden seed, disabled chatter or replay modifiers.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Trial = preload("res://src/sim/siege/siege_session_director.gd")
const GEN := 1461


func _defense() -> SimWorld:
	var db := GameDB.load_default(20)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_fresh_raven_keep_defense_import() -> void:
	var source := _defense()
	assert_true(source.commander != null and source.commander.west_front)
	assert_true(source.talk != null)
	assert_eq(source.siege.ring_turrets.towers.size(), 8)
	assert_eq(source.siege.towers.size(), 3)
	assert_eq(source.siege.traps.size(), 3)
	assert_eq(source.squads.size(), 12)
	assert_eq(source.units.size(), 72)
	assert_eq(source.commander.waves, 0)
	assert_eq(source.siege.machines.size(), 0)
	assert_eq(source.opening.kind, "reserve")
	var original := Recorder.new().capture(source, GEN)
	var owner := SiegeSession.start_defense(source, GEN)
	assert_true(original == Recorder.new().capture(source, GEN))
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("Real day-one import refused")
		return
	var reference := _defense()
	assert_true(owner.snapshot() == Recorder.new().capture(reference, GEN))
	assert_false(owner.step(PackedInt64Array([SiegeSession.Command.HIRE, 0])))
	assert_true(owner.snapshot() == original)
	assert_true(Recorder.new().capture(source, GEN) == original)


func test_reject_running_director_and_out_of_phase_opening() -> void:
	var world := _defense()
	world.opening.complete = true
	assert_true(SiegeSession.start_defense(world, GEN) == null)
	world.opening.complete = false
	world.step()
	assert_eq(world.commander.waves, 1)
	assert_true(world.units.size() > 72)
	assert_true(world.siege.machines.size() > 0)
	assert_true(SiegeSession.start_defense(world, GEN) == null)


func _bits(value: float) -> int:
	var bytes := PackedFloat64Array([value]).to_byte_array()
	return bytes.decode_s64(0)


func _plan(world: SimWorld) -> PackedInt64Array:
	var d := world.commander
	var c := world.camp
	var result := PackedInt64Array(
		[
			d.budget,
			d.spent,
			d.west_spent,
			d.main_section,
			d.next_wave,
			d.plan.kind,
			c.spent,
			c.stakes,
			world.siege.engine_rate,
			c.buildings.size()
		]
	)
	for kind in c.buildings:
		result.append(EnemyCamp.BUILDINGS.find(kind))
	result.append(c.tents.size())
	for tent in c.tents:
		result.append(EnemyCamp.BRANCHES.find(StringName(str(tent["branch"]))))
		result.append(DataConvert.to_int(tent["level"]))
		result.append(DataConvert.to_int(tent["spent"]))
	for engine in world.siege.machines:
		result.append_array(
			PackedInt64Array(
				[
					1,
					Trial.ENGINES.find(engine.profile.id),
					engine.target_section,
					_bits(engine.pos.x),
					_bits(engine.pos.y),
					_bits(engine.march_x),
					engine.hp,
					engine.bearers
				]
			)
		)
	for squad in world.allied_squads(1):
		result.append_array(
			PackedInt64Array(
				[
					0,
					Trial.kinds().find(squad.def.id),
					squad.assault_lane,
					_bits(squad.anchor.x),
					_bits(squad.anchor.y),
					_bits(squad.march_x),
					0,
					-1
				]
			)
		)
	return result


func test_camp_and_first_two_front_purchases_against_real_director() -> void:
	var source := _defense()
	var owner := SiegeSession.start_defense(source, GEN)
	var reference := _defense()
	var observed := PackedInt64Array()
	reference.step(
		func(tag: StringName) -> void:
			if tag == &"director":
				observed.append_array(_plan(reference))
	)
	assert_eq(reference.commander.waves, 1)
	assert_eq(reference.siege.machines.size(), 9)
	assert_eq(reference.allied_squads(1).size(), 8)
	assert_eq(reference.camp.tents.size(), 2)
	assert_true(observed.size() > 100)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null or not owner.frame().has("first_wave"):
		fail("Real first-wave plan refused")
		return
	var planned: PackedInt64Array = owner.frame()["first_wave"]
	assert_eq(planned.size(), observed.size())
	for i in mini(planned.size(), observed.size()):
		if planned[i] != observed[i]:
			fail("First wave field %d: native %d != reference %d" % [i, planned[i], observed[i]])
			return
	planned.clear()
	var again: PackedInt64Array = owner.frame()["first_wave"]
	assert_true(observed == again)
	assert_true(Recorder.new().capture(source, GEN) == owner.snapshot())


func test_both_fronts_repeated_purchases_and_reserves() -> void:
	var source := _defense()
	var original := Recorder.new().capture(source, GEN)
	var owner := SiegeSession.start_defense(source, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("First wave unsupported")
		return
	var reference := _defense()
	for i in 1370:
		reference.step()
		if not owner.step() or owner.snapshot() != Recorder.new().capture(reference, GEN):
			fail("Defense mismatch: tick %d" % (i + 1))
			return
		if i == 0:
			assert_eq(reference.units.size(), 132)
			assert_eq(reference.siege.machines.size(), 9)
		if i == 509:
			assert_eq(reference.get_squad(17).wall_section, 60)
			assert_true(reference.siege.fortress.segment(60).captured)
			assert_eq(reference.get_squad(18).wall_section, -1)
		if i == 599:
			assert_eq(reference.get_squad(17).wall_section, -1)
			assert_eq(reference.get_squad(18).wall_section, 60)
		if i == 684:
			assert_true(reference.get_squad(17).target_squad_id > 0)
			assert_false(reference.siege.machines[4].active())
			assert_eq(reference.tick + 1, reference.commander.next_wave)
		if i == 685:
			assert_eq(reference.commander.waves, 2)
			assert_eq(reference.commander.spent, 2570)
			assert_eq(reference.commander.west_spent, 1390)
			assert_eq(reference.commander.ruses.target, 5)
			assert_eq(reference.siege.crown_reserves_left, 3)
		if i == 1099:
			assert_eq(reference.siege.crown_reserves_left, 2)
		if i == 1259:
			assert_eq(reference.get_squad(15).wall_section, 8)
			assert_eq(reference.siege.crown_reserves_left, 1)
	assert_eq(reference.get_squad(15).wall_section, -1)
	assert_true(reference.commander.ruses.turned)
	assert_eq(reference.tick + 1, reference.commander.next_wave)
	var before := owner.snapshot()
	assert_false(owner.step())
	assert_true(owner.snapshot() == before)
	assert_true(Recorder.new().capture(source, GEN) == original)
