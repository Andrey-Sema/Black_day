extends TestCase
## Day one of Saltbreak Pier, Oathbound company on a windy river port.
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


func test_pier_gate_objective_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "saltbreak_pier")
	var expected := _story_profile(db, "saltbreak_pier")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 46137)
	assert_eq(d.escalation, 20)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 972)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	assert_eq(w.water.areas.size(), 3)
	var saved := w.water.areas[0]
	w.water.areas[0] = saved.grow(-1)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas[0] = saved
	w.front.objective = "evacuate"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "gates"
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
		fail("Saltbreak Pier not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Saltbreak Pier mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 10500)
				assert_eq(d.west_spent, 3900)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				assert_eq(w.get_squad(43).lane_offset.x, 640.0)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.spent, 19870)
				assert_eq(d.west_spent, 6870)
				assert_eq(w.get_squad(93).lane_offset.x, 375.0)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1365)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("evacuated"))
	assert_false(r.has("sortie_hp"))
	# Do not accept a win with both eastern gates gone, even with the west intact.
	var receipt := r.duplicate(true)
	receipt.winner = 0
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	for index: int in [9, 16]:
		receipt.walls[index] = 0
	for index: int in [53, 60]:
		receipt.walls[index] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_false(terminal.front.objective_met(terminal))
	assert_false(Day.DefenseDay.restore(terminal, receipt, owner._types))
	receipt.walls[16] = 1
	assert_true(Day._fort(terminal, receipt))
	assert_true(terminal.front.objective_met(terminal))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_pier_open_gate_reaches_third_wave() -> void:
	# The independent run with this real order continued six ticks beyond
	# the control's death to reach wave three. Keep a compact command replay.
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "saltbreak_pier")
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Saltbreak Pier gate order not admitted")
		return
	var owner := day.session
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var order := SiegeCommand.create(1, SiegeCommand.Action.OPEN_GATE, 9)
	var packet := preload("res://src/core/siege_live_orders.gd").encode(w, owner, order)
	assert_eq(packet, PackedInt64Array([SiegeSession.Command.OPEN, 9]))
	for tick in range(1, 1427):
		if not owner.step(packet):
			fail("Pier gate order refused at %d" % tick)
			return
		packet = PackedInt64Array()
		if tick == 1371:
			assert_eq(owner.frame().events, 1642)
	assert_false(owner.step())
	var result := owner.frame()
	assert_eq(result.tick, 1426)
	assert_eq(result.events, 1785)
	assert_eq(result.winner, 1)
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))


func test_harbor_fog_shock_evacuation_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "harbor_refuge")
	var expected := _story_profile(db, "harbor_refuge")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 46334)
	assert_eq(d.escalation, 21)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.siege.incidents.barn_gold, 1110)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "clear"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "fog"
	assert_eq(w.water.areas.size(), 3)
	var saved := w.water.areas[0]
	w.water.areas[0] = saved.grow(-1)
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas[0] = saved
	w.front.objective = "gates"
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
		fail("Harbor Refuge not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Harbor Refuge mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.get_squad(1).shock, db.rules.misfortune.omen_shock)
				assert_eq(w.get_squad(52).def.id, &"refugees")
				assert_eq(w.get_squad(53).def.id, &"refugees")
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				assert_eq(d.captain_kinds, [&"shield_captain", &"shield_captain"])
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER)
				assert_eq(d.spent, 7220)
				assert_eq(d.west_spent, 3900)
			472:
				assert_eq(w.get_squad(40).def.id, &"musketeer")
				assert_eq(w.get_squad(40).target_squad_id, -1)
			494:
				assert_eq(w.front.evacuated, 0)
			495:
				assert_eq(w.front.evacuated, 2)
			520:
				assert_eq(w.front.evacuated, 5)
			598:
				assert_eq(w.front.evacuated, 15)
			600:
				assert_eq(w.front.evacuated, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.W)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.spent, 18745)
				assert_eq(d.west_spent, 9840)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1509)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	var bad := r.duplicate(true)
	bad.winner = 0
	bad.evacuated = w.front.front_rules.evacuate_required - 1
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(Day.DefenseDay._camp(terminal, bad, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_harbor_visibility_is_not_just_a_weather_label() -> void:
	# Control: keep dark omen odds, terrain, clock and purchases identical;
	# vary only the sight coefficient on an isolated weather object.
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "harbor_refuge")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var weather := RulesCatalog.Weather.new()
	weather.pass_speed = db.rules.weather.pass_speed
	weather.ford_speed = db.rules.weather.ford_speed
	weather.port_speed = db.rules.weather.port_speed
	weather.rain_misfire_chance = db.rules.weather.rain_misfire_chance
	weather.low_visibility = 0.999
	w.front.weather_rules = weather
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	var owner := SiegeSession._begin_defense(w, GEN, true)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("Harbor sight control refused")
		return
	var rec := Recorder.new()
	for tick in range(1, 473):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Harbor visibility control drifted at %d" % tick)
			return
		if tick == 1:
			assert_eq(w.get_squad(1).shock, db.rules.misfortune.omen_shock)
	assert_eq(w.get_squad(40).target_squad_id, 12)
	assert_eq(db.rules.weather.low_visibility, 0.71)


func test_bridge_gate_objective_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "tarn_bridge")
	var expected := _story_profile(db, "tarn_bridge")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 40137)
	assert_eq(d.escalation, 26)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(w.siege.incidents.barn_taken)
	assert_eq(w.water.areas.size(), 4)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	w.siege.incidents.barn_taken = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_taken = false
	# Mirror the four independent C++ sweeps in bridge_controls. Remove each
	# blocker to prove that the overlapping area cannot pass for its neighbour.
	var start := PackedVector2Array(
		[Vector2(1200, 500), Vector2(1200, 700), Vector2(1300, 608), Vector2(1300, 608)]
	)
	var dest := PackedVector2Array(
		[Vector2(1221, 500), Vector2(1221, 700), Vector2(1300, 540), Vector2(1300, 676)]
	)
	var bank := PackedVector2Array(
		[Vector2(1212.75, 500), Vector2(1212.75, 700), Vector2(1300, 548.25), Vector2(1300, 667.75)]
	)
	for i in 4:
		assert_true(w.water.blocked(start[i], dest[i], 4))
		assert_eq(w.water.step(start[i], dest[i], 4), bank[i])
		assert_eq(w.water.dry(dest[i], 4), bank[i])
		assert_eq(w.water.goal(start[i], dest[i], 4), bank[i])
		var area := w.water.areas[i]
		w.water.areas.remove_at(i)
		assert_false(w.water.blocked(start[i], dest[i], 4))
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas.insert(i, area)
	assert_false(w.water.blocked(Vector2(1200, 608), Vector2(1400, 608), 4))
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Tarn Bridge not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Tarn Bridge mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.main_section, 8)
				assert_eq(d.spent, 8045)
				assert_eq(d.west_spent, 3615)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.captain_kinds, [&"shield_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.spent, 16315)
				assert_eq(d.west_spent, 6585)
			1371:
				assert_eq(d.spent, 24460)
				assert_eq(d.west_spent, 9555)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1585)
	assert_false(w.siege.incidents.barn_taken)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("barn_taken"))
	var receipt := r.duplicate(true)
	receipt.barn_taken = true
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(Day._fort(terminal, receipt))
	assert_false(Day.DefenseDay.restore(terminal, receipt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_watch_gate_objective_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "floodgate_watch")
	var expected := _story_profile(db, "floodgate_watch")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 40925)
	assert_eq(d.escalation, 29)
	assert_eq(w.siege.incidents.barn_gold, 0)
	assert_false(w.siege.incidents.barn_taken)
	assert_eq(w.water.areas.size(), 4)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_gold = 0
	w.siege.incidents.barn_taken = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_taken = false
	assert_false(d.raid)
	assert_eq(w.front.weather, "night")
	assert_eq(w.front.visibility(), 0.71)
	w.front.weather = "rain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Floodgate Watch not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Floodgate Watch mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 4420)
				assert_eq(d.west_spent, 2110)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.captain_kinds, [&"drill_captain", &"drill_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER)
				assert_eq(d.spent, 8900)
				assert_eq(d.west_spent, 4445)
			926:
				assert_eq(w.get_squad(26).def.id, &"imperial_guard")
				assert_eq(w.get_squad(6).def.id, &"archer")
				assert_eq(w.get_squad(6).target_squad_id, -1)
			1371:
				assert_eq(d.spent, 13705)
				assert_eq(d.west_spent, 6845)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 1669)
	assert_false(w.siege.incidents.barn_taken)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_false(r.has("barn_taken"))
	var receipt := r.duplicate(true)
	receipt.barn_taken = true
	var terminal := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(Day._fort(terminal, receipt))
	assert_false(Day.DefenseDay.restore(terminal, receipt, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_watch_visibility_is_not_just_a_weather_label() -> void:
	# Control: keep dark omen odds, terrain, clock and purchases identical;
	# vary only the sight coefficient on an isolated weather object.
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "floodgate_watch")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	var weather := RulesCatalog.Weather.new()
	weather.pass_speed = db.rules.weather.pass_speed
	weather.ford_speed = db.rules.weather.ford_speed
	weather.port_speed = db.rules.weather.port_speed
	weather.rain_misfire_chance = db.rules.weather.rain_misfire_chance
	weather.low_visibility = 0.999
	var baseline := SiegeSession._begin_defense(w, GEN, true)
	w.front.weather_rules = weather
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	var control := SiegeSession._begin_defense(w, GEN, true)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(control == null and baseline == null)
		return
	if baseline == null or control == null:
		fail("Floodgate sight control refused")
		return
	var rec := Recorder.new()
	for tick in range(1, 927):
		w.step()
		if not control.step() or not baseline.step() or rec.capture(w, GEN) != control.snapshot():
			fail("Floodgate control mismatch at %d" % tick)
			return
		if (baseline.snapshot() == control.snapshot()) != (tick < 926):
			fail("Unexpected start of night sight divergence at %d" % tick)
			return
	assert_eq(w.get_squad(6).target_squad_id, 26)
	assert_eq(db.rules.weather.low_visibility, 0.71)
