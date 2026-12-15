extends TestCase
## Day one of Troll Causeway, Oathbound sortie facing the rain-soaked ford.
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


func test_causeway_dual_columns_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "troll_causeway")
	var expected := _story_profile(db, "troll_causeway")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 17352)
	assert_eq(d.escalation, 23)
	assert_eq(w.siege.fortress.gates.size(), 3)
	assert_eq(w.siege.incidents.barn_gold, 940)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	assert_eq(w.water.areas.size(), 2)
	var camp := w.siege.get_machine(w.front.camp_id)
	assert_eq(camp.id, 1)
	assert_eq(camp.hp, 225)
	camp.hp -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	camp.hp += 1
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "sortie"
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
		fail("Troll Causeway not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Troll Causeway mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 1880)
				assert_eq(d.west_spent, 1495)
				assert_eq(w.get_squad(14).escort_id, 13)
				assert_eq(w.get_squad(16).escort_id, 15)
				assert_eq(w.get_squad(17).def.id, &"sapper")
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.ruses.reserve_at, 361)
			360:
				assert_eq(d.ruses.reserve_gold, 893)
				assert_eq(d.spent, 1880)
			361:
				assert_eq(d.ruses.reserve_gold, 0)
				assert_eq(d.spent, 2655)
				assert_eq(w.get_squad(30).def.id, &"wight")
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.spent, 5255)
				assert_eq(d.west_spent, 2990)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.SPADE)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(w.get_squad(51).def.id, &"wight")
				assert_eq(w.get_squad(51).lane_offset.x, 375.0)
				assert_eq(w.get_squad(55).def.id, &"hill_giant")
				assert_eq(d.spent, 7855)
				assert_eq(d.west_spent, 4750)
			1704:
				# The surviving second captain protects himself and the reserve.
				assert_eq(w.get_squad(16).shock, 24)
				assert_eq(w.get_squad(28).shock, 11)
				assert_eq(w.get_squad(29).shock, 14)
			1782, 1898:
				# Airborne scouts are already close, but the column is not.
				assert_false(d.ruses.turned)
			1899:
				assert_true(d.ruses.turned)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 4652)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_eq(r.sortie_hp, 225)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
