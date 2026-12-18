extends TestCase
## Day-one well objectives and the Hollow Host with or without a well.
const Publication = preload("res://src/sim/siege/siege_publication.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33052
const Live = preload("res://src/core/siege_live.gd")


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


func test_silt_night_and_summoning() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "silt_well")
	var expected := _story_profile(db, "silt_well")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 43728)
	assert_eq(w.front.visibility(), 0.71)
	assert_eq(w.front.raise_limit(w), 16)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	w.front.raised = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.raised = 0
	d.escalation -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.escalation += 1
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Silt Well not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	var publications := Publication.new()
	assert_true(publications.connect_owner(owner, w))
	var expected_log := []
	var actual_log := []
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		var before := w.front.raised
		w.step()
		for i in range(before, w.front.raised):
			var squad := w.squads[i - w.front.raised]
			assert_eq(squad.def.id, &"risen")
			expected_log.append([tick, squad.id])
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Silt Well mismatch at tick %d" % tick)
			return
		if tick % 50 == 0 or w.get_winner() != SimWorld.NO_WINNER:
			var batch := publications.pending()
			for entry: Array in batch.order:
				if entry[2] == &"notice" and entry[3] == SiegeDisplayEvent.RAISED:
					actual_log.append([entry[1], entry[4]])
			assert_eq(actual_log, expected_log)
			assert_true(publications.acknowledge(GEN, DataConvert.to_int(batch.through)))
			assert_eq(publications.pending().order, [])
		match tick:
			1:
				assert_eq(d.spent, 6360)
				assert_eq(d.west_spent, 3090)
				assert_eq(d.captain_kinds, [&"war_captain", &"war_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
				assert_eq(w.siege.machines[9].profile.id, &"great_tower")
				assert_eq(w.siege.machines[9].hp, 1475)
			858, 1431:
				var column := w.get_squad(39 if tick == 858 else 94)
				assert_eq(column.def.id, &"bone_guard" if tick == 858 else &"risen")
				assert_eq(column.order, SimSquad.Order.ATTACK_MOVE)
				assert_eq(column.order_point, w.front.well_point(w))
			1220:
				assert_eq(w.front.raised, 1)
				assert_eq(w.get_squad(92).def.id, &"risen")
			1371:
				assert_eq(d.spent, 16445)
				assert_eq(d.west_spent, 7850)
			2460, 2540:
				assert_eq(w.get_squad(15).members[0].hp, 201 if tick == 2460 else 10)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2627)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.raised, 12)
	assert_eq(w.front.raised, r.raised)
	for bad: Variant in [11, 17, "12"]:
		var forged := r.duplicate()
		forged.raised = bad
		assert_false(Day.DefenseDay.restore_well(w, forged))
		assert_eq(w.front.raised, 12)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_silt_restore_does_not_repeat_notices() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	const Proof = preload("res://src/core/siege_proof.gd")
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "silt_well")
	var replay := CampaignBattle.scenario(p.battle, db)
	var saved := BattleSetup.from_replay(db, replay)
	var original := Live.new()
	if not original.open(saved, p.battle, GEN, true):
		fail("Silt display unavailable")
		return
	var effects: Array[SimEvent] = []
	for i in 1431:
		if not original.advance(saved):
			fail("Silt not applied")
			return
		if (i + 1) % 32 == 0 or i == 1430:
			if not original.present(saved, effects):
				fail(original.stopped)
				return
			effects.clear()
	assert_eq(saved.front.raised, 5)
	var restored := BattleSetup.from_replay(db, replay)
	var live := Live.new()
	if (
		not live.open(restored, p.battle, GEN + 1, true)
		or not live.restore(restored, 1431, [], Proof.claim(saved))
	):
		fail("Silt could not restore: " + live.stopped)
		return
	assert_eq(restored.front.raised, 5)
	assert_false(restored.siege.warning_log.has("The dead are rising"))
	assert_true(live.enable_display(restored))
	assert_true(live.take_display(restored).is_empty())
	_check_restored_log(live, restored)


func _check_restored_log(live: Live, restored: SimWorld) -> void:
	var effects: Array[SimEvent] = []
	var heard := []
	var log := []
	for t in range(1432, 2628):
		if not live.advance(restored):
			fail("Stopped before %d" % t)
			return
		if t % 40 and t != 2627:
			continue
		var pending := live._feed.pending()
		for item: Array in pending.order:
			if item[2] == &"notice" and item[3] == SiegeDisplayEvent.RAISED:
				log.append([item[1], item[4]])
		if not live.present(restored, effects):
			fail(live.stopped)
			return
		var before := restored.siege.notice_count
		live.take_display(restored)
		var after := restored.siege.notice_count
		for n in range(
			maxi(0, restored.siege.warning_log.size() - (after - before)),
			restored.siege.warning_log.size()
		):
			if restored.siege.warning_log[n] == "The dead are rising":
				heard.append(t)
		assert_true(live.take_display(restored).is_empty())
		assert_eq(restored.siege.notice_count, after)
	assert_eq(
		log,
		[[2280, 137], [2360, 141], [2380, 142], [2460, 143], [2480, 144], [2560, 145], [2580, 146]]
	)
	assert_eq(heard, [2280, 2360, 2400, 2480, 2480, 2560, 2600])
	assert_eq(restored.front.raised, 12)
	assert_eq(live.display.stats()[&"repeated_events"], 0)


func test_fen_hold_with_mixed_retinues() -> void:
	_hold_ford("fen_lantern")


func test_sluice_wet_ford_and_shield_officer() -> void:
	_hold_ford("black_sluice")


func _hold_ford(mission: String) -> void:
	var rain := mission == "black_sluice"
	var db := GameDB.load_default(20)
	var p := _story_profile(db, mission)
	var expected := _story_profile(db, mission)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 44319 if rain else 43137)
	assert_eq(w.front.visibility(), 1.0 if rain else 0.71)
	assert_eq(w.front.objective, "hold")
	assert_eq(w.siege.incidents.barn_gold, 1355 if rain else 0)
	assert_eq(w.water.areas.size(), 4)
	for i in 4:
		var area := w.water.areas[i]
		w.water.areas.remove_at(i)
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		w.water.areas.insert(i, area)
	assert_eq(w.front.raise_limit(w), 16)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "night"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain" if rain else "fog"
	if rain:
		var inc := w.siege.incidents
		assert_eq(inc.barn_spot, Vector2(2070, 1618))
		inc.barn_spot.x += 1.0
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		inc.barn_spot.x -= 1.0
		inc.barn_gold = 0
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
		inc.barn_gold = 1355
	w.front.raised = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.raised = 0
	d.escalation -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.escalation += 1
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail(mission + " not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	var publications := Publication.new()
	assert_true(publications.connect_owner(owner, w))
	var expected_log := []
	var actual_log := []
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		var before := w.front.raised
		w.step()
		for i in range(before, w.front.raised):
			var squad := w.squads[i - w.front.raised]
			assert_eq(squad.def.id, &"risen")
			expected_log.append([tick, squad.id])
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("%s mismatch at tick %d" % [mission, tick])
			return
		if tick % 50 == 0 or w.get_winner() != SimWorld.NO_WINNER:
			var batch := publications.pending()
			for entry: Array in batch.order:
				if entry[2] == &"notice" and entry[3] == SiegeDisplayEvent.RAISED:
					actual_log.append([entry[1], entry[4]])
			assert_eq(actual_log, expected_log)
			assert_true(publications.acknowledge(GEN, DataConvert.to_int(batch.through)))
			assert_eq(publications.pending().order, [])
		match tick:
			1:
				assert_eq(d.spent, 6340 if rain else 8890)
				assert_eq(d.west_spent, 3090)
				assert_eq(
					d.captain_kinds,
					[&"shield_captain" if rain else &"drill_captain", &"war_captain"]
				)
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(17).escort_id, 16)
			686:
				assert_eq(d.spent, 11730 if rain else 16820)
				assert_eq(d.west_spent, 5690)
			1371:
				assert_eq(d.spent, 16425 if rain else 24260)
				assert_eq(d.west_spent, 7850)
			1419:
				assert_eq(expected_log, [] if rain else [[1320, 108]])
			1420:
				assert_eq(
					expected_log, [[1420, 112]] if rain else [[1320, 108], [1420, 150], [1420, 151]]
				)
			1750:
				for id: int in [15, 17]:
					var officer := w.get_squad(id)
					assert_eq(officer.escort_id, id - 1)
					assert_true(
						(
							officer.anchor.x > (1217.0 if rain else 1250.0)
							and officer.anchor.x < 1350.0
						)
					)
			2020:
				assert_eq(w.front.raised, 4 if rain else 16)
			2450:
				assert_eq(w.get_squad(15).anchor.x < 1100.0, not rain)
				assert_true(w.get_squad(17).anchor.x < 1100.0)
			2660:
				assert_eq(w.front.raised, 16)
			3199:
				if rain:
					assert_eq(w.get_squad(17).members[0].hp, 416)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3206 if rain else 3395)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.raised, 16)
	assert_eq(r.has("barn_taken"), rain)
	if rain:
		assert_eq(r.barn_taken, false)
	assert_false(r.has("well_taint") or r.has("well_lost"))
	assert_eq(w.front.raised, r.raised)
	for bad: Variant in [15, 17, "16"]:
		var forged := r.duplicate()
		forged.raised = bad
		assert_false(Day.DefenseDay.restore_well(w, forged))
		assert_eq(w.front.raised, 16)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
