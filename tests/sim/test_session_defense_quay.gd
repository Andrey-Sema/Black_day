extends TestCase
## Day one of Silver Quay, including both airborne approaches to the fogbound port.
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


func test_quay_dual_columns_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "silver_quay")
	var expected := _story_profile(db, "silver_quay")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 13890)
	assert_eq(d.escalation, 19)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 1358)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_eq(w.water.areas.size(), 1)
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
		fail("Silver Quay not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Silver Quay mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.LINE)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 2725)
				assert_eq(d.west_spent, 1195)
				assert_eq(w.get_squad(21).def.id, &"troll")
				for id: int in [27, 28]:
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
				assert_eq(d.plan.kind, AttackPlan.Kind.A)
				assert_eq(w.get_squad(41).def.id, &"wyvern")
				assert_eq(w.get_squad(43).def.id, &"wyvern")
				assert_eq(w.get_squad(44).def.id, &"hill_giant")
				assert_eq(d.spent, 5560)
				assert_eq(d.west_spent, 2565)
			745:
				# Full sight instead of fog selects squad 22 here.
				assert_eq(w.get_squad(7).target_squad_id, -1)
			1036:
				# Generic fear in place of Wild Host terror gives 114 instead.
				assert_eq(w.get_squad(4).resolve, 106)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.WEDGE)
				assert_eq(w.get_squad(57).def.id, &"harpy")
				assert_eq(d.spent, 8470)
				assert_eq(d.west_spent, 4325)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 4628)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_quay_gate_routed_squads_do_not_contest_the_keep() -> void:
	# Opening the eastern gate at t1 results in six routed defenders
	# overlapping the two live attackers at the keep on t4098.
	var db := GameDB.load_default(20)
	var story := _story_profile(db, "silver_quay")
	var day := Day.new()
	var ok := day.begin(story.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(ok)
		return
	if not ok:
		fail("Silver Quay gate not admitted")
		return
	var owner := day.session
	var order := PackedInt64Array([SiegeSession.Command.OPEN, 9])
	for tick in range(1, 4399):
		if not owner.step(order):
			fail("Silver Quay gate aborted on tick %d" % tick)
			return
		order.clear()
		if tick == 4097:
			assert_eq(owner.snapshot()[10], 0)
		if tick == 4098:
			assert_eq(owner.snapshot()[10], 1)
		if tick == 4397:
			assert_eq(owner.snapshot()[10], 300)
	# SiegeBattle checks the loss of the general before updating the keep.
	assert_eq(owner.snapshot()[4], 1)
	assert_eq(owner.snapshot()[10], 300)
