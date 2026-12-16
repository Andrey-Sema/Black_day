extends TestCase
## A real Raven Keep native owner with a fixture-only, capped field-wall admission.


func _raven(db: GameDB) -> SimWorld:
	var state := StoryProfile.new().prepare(db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _check_prefix(db: GameDB, west: bool) -> void:
	var generation := 171 if west else 170
	var source := _raven(db)
	var owner := SiegeSession.start_defense(source, generation)
	assert_true(owner != null, "plain Raven Keep must already admit the native owner")
	if owner == null:
		return
	var reference := _raven(db)
	var works := reference.siege.works
	var wall := works.fortress
	var center := Vector2(wall.ring.rear_x - 280.0 if west else wall.x + 480.0, 0.0)
	center.y = reference.bounds.position.y + 210.0
	var length := works.catalog.number("field_wall_length")
	assert_true(works.build_wall(center, false) != null)
	assert_true(works.build_wall(center + Vector2.DOWN * length, false) != null)
	assert_eq(works.walls.size(), 2)
	if works.walls.size() != 2:
		return
	assert_true(SiegeSession.start_defense(reference, generation + 10) == null)
	var packet := ShieldBreak.field_rows(works)
	var accepted: Variant = owner._native.call(&"configure_shield_fixture", generation, packet)
	assert_eq(accepted, true)
	if accepted != true:
		return
	var expected_lane := ShieldBreak._line_lane(works)
	assert_true(expected_lane != null)
	if expected_lane == null:
		return
	var enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	for tick in range(1, 21):
		var stepped := owner.step()
		assert_true(stepped, "forced owner must step through tick %d" % tick)
		if not stepped:
			break
		reference.step()
		var frame := owner.frame()
		assert_eq(frame.get("tick"), tick)
		assert_eq(frame.get("shield_fixture_walls"), packet, "wall IDs, geometry and HP remain live")
		assert_eq(frame.get("shield_fixture_solids"), 2, "turret refresh must retain field obstacles")
		var observed: PackedFloat64Array = frame.get("shield_fixture", PackedFloat64Array())
		assert_eq(observed.size(), 15)
		if observed.size() != 15:
			break
		assert_eq(observed[0], float(expected_lane.index))
		assert_eq(observed[1], float(reference.commander.spent))
		assert_eq(observed[2], float(reference.commander.west_spent))
		assert_eq(observed[14], 1.0, "single real native notice")
		var first := reference.siege.machines.size() - 3
		for item in 3:
			var m := reference.siege.machines[first + item]
			var slot := 3 + item * 3
			assert_eq(m.profile.id, ShieldBreak.ENGINES[item])
			assert_near(observed[slot], m.pos.x, 0.0001, "machine x at tick %d" % tick)
			assert_near(observed[slot + 1], m.pos.y, 0.0001, "machine y at tick %d" % tick)
			assert_near(observed[slot + 2], m.march_x)
		var s := reference.squads[reference.squads.size() - 1]
		assert_eq(s.def.id, &"sapper")
		assert_near(observed[12], s.anchor.x, 0.0001, "sapper x at tick %d" % tick)
		assert_near(observed[13], s.anchor.y, 0.0001, "sapper y at tick %d" % tick)
	NativeBridge.enabled = enabled
	assert_false(owner.step(), "no play past the verified fixture prefix")


func test_real_raven_shield_fixture_prefix_has_two_live_fronts() -> void:
	if not NativeBridge.enabled or not ClassDB.class_exists(&"NativeSiegeSession"):
		return
	var witness := ClassDB.instantiate(&"NativeSiegeSession") as RefCounted
	if witness == null or not witness.has_method(&"configure_shield_fixture"):
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_check_prefix(db, false)
	_check_prefix(db, true)
