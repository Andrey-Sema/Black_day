extends TestCase
## Day one of Last Lock, Oathbound company on a clear ford with a paid marshal.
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


func test_lock_marshal_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "last_lock")
	var expected := _story_profile(db, "last_lock")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 41910)
	assert_eq(d.escalation, 32)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "double"
	assert_true(w.front.boss)
	assert_eq(w.front.boss_squad, -1)
	w.front.boss_kind = &"drill_captain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss_kind = &"imperial_marshal"
	w.front.boss = false
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.boss = true
	w.front.weather = "rain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_eq(w.water.areas.size(), 2)
	for bank: int in [0, 1]:
		var saved := w.water.areas[bank]
		w.water.areas[bank] = saved.grow(-1)
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas[bank] = saved
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "commander"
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
		fail("Last Lock not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Last Lock mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 5700)
				assert_eq(d.west_spent, 2720)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"shield_captain", &"shield_captain"])
				assert_eq(w.front.boss_squad, 13)
				var leader := w.get_squad(w.front.boss_squad)
				assert_eq(leader.def.id, &"imperial_marshal")
				assert_eq(leader.members[0].hp, 969)
				assert_eq(w.get_squad(16).escort_id, 16 - 1)
				assert_eq(w.get_squad(18).escort_id, 18 - 1)
			1125:
				var unit := w.get_unit(73)
				assert_eq(unit.squad_id, 13)
				assert_false(w.water.wet(unit.pos, 0))
				assert_true(unit.pos.x > 1288 and unit.pos.x < 1332)
				assert_true(unit.pos.y > 544 and unit.pos.y < 672)
				assert_eq(w.front.layout_speed(unit.pos), 1.0)
				assert_eq(unit.hp, 969)
				assert_eq(w.siege.incidents.barn_gold, 0)
				assert_false(w.siege.incidents.barn_taken)
			1325:
				assert_true(w.get_unit(73).pos.x < 1217)
				assert_eq(w.get_unit(73).hp, 969)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1693)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	assert_eq(r.boss_squad, 13)
	assert_false(r.has("barn_taken"))
	assert_false(r.boss_fell as bool)
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(day._army(terminal, r))
	var receipt := r.duplicate(true)
	receipt.boss_squad = 16
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	receipt.boss_squad = 13
	receipt.boss_fell = true
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	receipt.boss_fell = false
	receipt.winner = 0
	assert_false(Day.DefenseDay._camp(terminal, receipt, owner._types))
	assert_true(Day.DefenseDay._camp(terminal, r, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
