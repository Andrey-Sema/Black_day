extends TestCase
## Two windborne retinues: the hillside stacks with, but does not replace, pass terrain.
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


func test_shale_hold_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "shale_beacon")
	var expected := _story_profile(db, "shale_beacon")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 46925)
	assert_eq(d.escalation, 23)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 1222)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "hill"
	var width := w.bounds.size.y
	for y: float in [652, 832, 1012]:
		for x: float in [1140, 1400]:
			assert_eq(w.front.speed(Vector2(x, y), width), 1.0)
		for x: float in [1141, 1399]:
			assert_eq(w.front.speed(Vector2(x, y), width), 0.72)
	for y: float in [651, 1013]:
		assert_eq(w.front.speed(Vector2(1120, y), width), 1.0)
		assert_eq(w.front.speed(Vector2(1121, y), width), 0.75)
		for x: float in [1140, 1400]:
			assert_eq(w.front.speed(Vector2(x, y), width), 0.75)
		for x: float in [1141, 1399]:
			assert_eq(w.front.speed(Vector2(x, y), width), 0.75 * 0.72)
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_true(w.water == null)
	w.front.terrain = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.terrain = "pass"
	w.siege.incidents.barn_gold = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1222
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "hold"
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
		fail("Shale Beacon not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Shale Beacon mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.main_section, 8)
				assert_eq(d.spent, 7240)
				assert_eq(d.west_spent, 3900)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 15 - 1)
				assert_eq(w.get_squad(17).escort_id, 17 - 1)
			951:
				var body := w.get_unit(155)
				assert_eq(body.squad_id, 27)
				assert_eq(w.front.speed(body.pos, width), 0.72)
				assert_eq(body.hp, 138)
			1100:
				assert_eq(w.front.speed(w.get_unit(155).pos, width), 0.72)
				assert_eq(w.get_unit(155).hp, 132)
				# Unit 134 runs outside the pass shoulder at the same time.
				var side := w.get_unit(134)
				assert_eq(side.squad_id, 23)
				assert_eq(w.front.speed(side.pos, width), 0.75 * 0.72)
				assert_eq(side.hp, 138)
			1255:
				assert_true(w.get_unit(155).pos.x <= 1140)
				assert_eq(w.front.speed(w.get_unit(155).pos, width), 1.0)
				assert_eq(w.get_unit(155).hp, 130)
			1300:
				assert_true(w.get_unit(155).pos.x < 1010)
				assert_eq(w.get_unit(155).hp, 130)
				assert_eq(w.front.speed(w.get_unit(134).pos, width), 0.75 * 0.72)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1381)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	assert_false(r.barn_taken as bool)
	assert_false(w.siege.incidents.barn_taken)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
