extends TestCase
## Day one of two rainy Empire well missions: the port and the inland mill.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33052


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


func test_tide_well_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tidevault")
	var expected := _story_profile(db, "tidevault")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 46728)
	assert_eq(d.escalation, 22)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "double"
	for pnt: Vector2 in [
		Vector2(1310, 608),
		Vector2(1310, 544),
		Vector2(1310, 672),
		Vector2(1288, 680),
		Vector2(1332, 680)
	]:
		assert_eq(w.front.layout_speed(pnt), 1.0)
	assert_eq(w.front.layout_speed(Vector2(1310, 673)), 0.45)
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	assert_eq(w.water.areas.size(), 1)
	var saved := w.water.areas[0]
	w.water.areas[0] = saved.grow(-1)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas[0] = saved
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "well"
	w.siege.incidents.barn_bandits = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = false
	assert_eq(w.front.well_point(w), Vector2(725, 832))
	w.front.well_taint = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.well_taint = 0
	w.front.well_lost = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.well_lost = false
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tidevault not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Tidevault mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 7240)
				assert_eq(d.west_spent, 3900)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.NONE)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.main_section, 8)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.spent, 13350)
				assert_eq(d.west_spent, 6870)
			778:
				assert_eq(w.get_squad(40).order, SimSquad.Order.ATTACK_MOVE)
				assert_eq(w.get_squad(40).order_point, w.front.well_point(w))
			1274:
				assert_eq(w.get_squad(27).order, SimSquad.Order.ATTACK_MOVE)
				assert_eq(w.get_squad(27).order_point, w.front.well_point(w))
				assert_true(w.get_unit(155).pos.x > 1012.57)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1284)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	assert_false(r.has("barn_taken"))
	assert_eq(r.well_taint, 0)
	assert_eq(r.well_lost, false)
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var receipt := r.duplicate(true)
	var cap := w.front.front_rules.well_poison_ticks
	receipt.erase("well_taint")
	assert_false(Day.DefenseDay.restore_well(terminal, receipt))
	for invalid: int in [-1, cap + 1, cap]:
		receipt.well_taint = invalid
		assert_false(Day.DefenseDay.restore_well(terminal, receipt))
	receipt.well_taint = 0
	receipt.well_lost = true
	assert_false(Day.DefenseDay.restore_well(terminal, receipt))
	receipt.well_taint = cap
	receipt.winner = 0
	assert_false(Day.DefenseDay.restore_well(terminal, receipt))
	receipt.winner = 1
	assert_true(Day.DefenseDay.restore_well(terminal, receipt))
	assert_false(Day.DefenseDay.restore_well(terminal, r))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_mill_well_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tarn_mill")
	var expected := _story_profile(db, "tarn_mill")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 40728)
	assert_eq(d.escalation, 28)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_true(w.water == null)
	assert_eq(w.front.layout_speed(Vector2(1310, 673)), 1.0)
	w.front.layout = "double"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	w.front.weather = "night"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	w.water = FrontWater.new(w.bounds)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water = null
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	assert_eq(w.front.well_point(w), Vector2(725, 832))
	w.front.well_taint = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.well_taint = 0
	w.front.well_lost = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.well_lost = false
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tarn Mill not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Tarn Mill mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 4085)
				assert_eq(d.west_spent, 2110)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"shield_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.A)
				assert_eq(d.main_section, 9)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.NONE)
				assert_eq(d.spent, 8355)
				assert_eq(d.west_spent, 4160)
			911, 1001:
				var column := w.get_squad(34 if tick == 911 else 27)
				assert_eq(column.order, SimSquad.Order.ATTACK_MOVE)
				assert_eq(column.order_point, w.front.well_point(w))
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.main_section, 8)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.spent, 12490)
				assert_eq(d.west_spent, 6560)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1749)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	assert_false(r.has("barn_taken"))
	assert_eq(r.well_taint, 0)
	assert_eq(r.well_lost, false)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
