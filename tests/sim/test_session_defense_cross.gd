extends TestCase
## Day one of Tarn Crossroads, Oathbound sortie facing the dry palisade.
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


func test_cross_dual_columns_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tarn_crossroads")
	var expected := _story_profile(db, "tarn_crossroads")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 41516)
	assert_eq(d.escalation, 31)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_true(w.water == null)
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
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	var gate := w.siege.fortress.segments[9]
	gate.leaves_open = false
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	gate.leaves_open = true
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tarn Crossroads not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Tarn Crossroads mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.SPADE)
				assert_eq(d.main_section, 9)
				assert_eq(d.spent, 3895)
				assert_eq(d.west_spent, 2435)
				assert_eq(w.get_squad(14).escort_id, 13)
				assert_eq(w.get_squad(16).escort_id, 15)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
			674:
				assert_eq(w.front.layout_speed(w.get_unit(107).pos), 0.45)
				assert_eq(w.get_unit(107).hp, 369)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.spent, 6660)
				assert_eq(d.west_spent, 5120)
			711:
				assert_eq(w.front.layout_speed(w.get_unit(107).pos), 1.0)
				assert_true(w.get_unit(107).pos.x < 1288)
				assert_eq(w.get_unit(107).hp, 341)
			800:
				assert_true(w.get_unit(107).pos.x < 1160)
				assert_eq(w.get_unit(107).hp, 316)
			1046:
				assert_eq(d.spent, 8290)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.main_section, 8)
				assert_eq(d.spent, 11055)
				assert_eq(d.west_spent, 7805)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1811)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_eq(r.sortie_hp, 225)
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var corrupt := r.duplicate(true)
	corrupt.sortie_hp = 226
	assert_false(Day.DefenseDay.restore(terminal, corrupt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_drowned_road_camp_and_shield_pair() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "fen_sunken_road")
	var expected := _story_profile(db, "fen_sunken_road")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 44516)
	assert_eq(d.escalation, 38)
	assert_eq(w.siege.fortress.gates.size(), 5)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_eq(w.water.areas.size(), 4)
	for i in 4:
		var zone := w.water.areas[i]
		w.water.areas[i] = zone.grow(-1.0)
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas[i] = zone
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
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	var gate := w.siege.fortress.segments[9]
	gate.leaves_open = false
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	gate.leaves_open = true
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("The Drowned Road not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("The Drowned Road mismatch at tick %d" % tick)
			return
		if tick == 1:
			assert_eq(d.spent, 3110)
			assert_eq(d.west_spent, 3090)
			assert_eq(d.captain_kinds, [&"shield_captain", &"shield_captain"])
			assert_eq(w.get_squad(14).escort_id, 13)
			assert_eq(w.get_squad(16).escort_id, 15)
		if tick == 1680:
			assert_true(w.get_squad(14).anchor.x < camp.pos.x)
			assert_true(w.get_squad(16).anchor.x > camp.pos.x)
			assert_eq(w.get_squad(14).members[0].hp, 521)
			assert_eq(w.get_squad(16).members[0].hp, 523)
		if tick == 361:
			assert_eq(d.spent, 5405)
		if tick == 686:
			assert_eq(d.spent, 7585)
			assert_eq(d.west_spent, 6180)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3452)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_eq(r.sortie_hp, 225)
	assert_eq(r.raised, 16)
	assert_false(r.has("barn_taken"))
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_eq(r.winner, 1)
	assert_true(day._army(terminal, r))
	assert_true(Day._fort(terminal, r))
	var false_hold := r.duplicate(true)
	false_hold.winner = 0
	assert_false(Day.DefenseDay.restore(terminal, false_hold, owner._types))
	terminal = BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var corrupt := r.duplicate(true)
	corrupt.sortie_hp = 226
	assert_false(Day.DefenseDay.restore(terminal, corrupt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
