extends TestCase
## Day one of River of Ash, sworn officers and escorts at the ford.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33039


func _story_profile(db: GameDB, mission: String) -> StoryProfile:
	const Veteran = preload("res://tests/sim/test_session_defense_pale.gd")
	var p := StoryProfile.new()
	p.completed = PackedStringArray(Veteran.predecessors(mission))
	if p.prepare(db, mission) == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_river_dual_columns_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "river_ash")
	var expected := _story_profile(db, "river_ash")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 16198)
	assert_eq(d.escalation, 22)
	assert_eq(w.siege.fortress.gates.size(), 3)
	assert_eq(w.siege.incidents.barn_gold, 1178)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_eq(w.water.areas.size(), 2)
	w.front.evac_started = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.evac_started = false
	w.front.objective = "sortie"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "evacuate"
	w.siege.incidents.barn_bandits = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = false
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("River of Ash not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("River of Ash mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 2790)
				assert_eq(d.west_spent, 1495)
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				for id: int in [30, 31]:
					assert_eq(w.get_squad(id).def.id, &"refugees")
					assert_eq(w.get_squad(id).members.size(), 8)
			494:
				assert_eq(w.front.evacuated, 0)
			495:
				assert_eq(w.front.evacuated, 2)
			520:
				assert_eq(w.front.evacuated, 5)
			598:
				assert_eq(w.front.evacuated, 15)
			599:
				assert_eq(w.front.evacuated, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(w.get_squad(40).escort_id, 39)
				assert_eq(w.get_squad(42).escort_id, 41)
				assert_eq(d.spent, 5650)
				assert_eq(d.west_spent, 2865)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.WEDGE)
				assert_eq(w.get_squad(61).def.id, &"harpy")
				assert_eq(w.get_squad(62).def.id, &"wight")
				assert_eq(d.spent, 8550)
				assert_eq(d.west_spent, 4360)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2661)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
