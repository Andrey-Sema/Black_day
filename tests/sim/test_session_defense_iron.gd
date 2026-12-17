extends TestCase
## First faction frontier; verify campaign, not just a hand-made recruit wave.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Diff = preload("res://tests/sim/checked_snapshot_difference.gd")
const GEN := 33039
const ROUTE := [
	"raven_keep",
	"salt_road",
	"white_mill",
	"linden_gate",
	"cinder_yard",
	"pale_bridge",
	"bellfoundry",
	"ash_citadel",
	"torch_vale",
	"marrow_gate",
	"drum_keep",
	"needle_fort",
	"brass_gate",
	"daybreak",
	"bracken_rise"
]


func _profile(db: GameDB) -> StoryProfile:
	var p := StoryProfile.new()
	p.completed = PackedStringArray(ROUTE)
	if p.prepare(db, "iron_pass") == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_oath_plain_pair_does_not_grant_front_admission() -> void:
	# A complete, save-valid day, not an injected test world with arbitrary flags.
	var db := GameDB.load_default(20)
	var refusals := {"faction": 0, "terrain": 0, "layout": 0}
	var wet := 0
	var hard := 0
	var total := 0
	var duplicate_levels := 0
	for mission: String in db.story.order:
		if db.story.is_assault(mission):
			continue
		var p := StoryProfile.new()
		var cursor := mission
		while cursor != db.story.start:
			var parent := ""
			for prior: String in db.story.order:
				if cursor in db.story.next_after(prior):
					parent = prior
					break
			if parent.is_empty() or parent in p.completed:
				fail("Invalid route for " + mission)
				return
			p.completed.insert(0, parent)
			cursor = parent
		if p.prepare(db, mission) == null:
			fail("Invalid story " + mission)
			return
		p = StoryCodec.decode(StoryCodec.encode(p), db)
		if p == null or not CampaignBattle.begin(p.battle, false):
			fail("Cannot replay " + mission)
			return
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		var f := w.front
		if f == null:
			continue
		total += 1
		var same_tier := mission in ["shale_beacon", "troll_causeway"]
		if same_tier or mission in ["river_ash", "tidevault", "tarn_orchards", "hearthward"]:
			duplicate_levels += 1
			var supported := mission != "hearthward"
			assert_eq(
				w.commander.escalation,
				23 if same_tier else 22 if mission in ["river_ash", "tidevault"] else 30
			)
			assert_eq(SiegeSession.Defense.Orchard.company_profile(w), supported, mission)
			var entry := Day.new()
			var native := NativeBridge.enabled and NativeBridge.available()
			assert_eq(entry.begin(p.battle, db, GEN), supported and native, mission)
			assert_eq(entry.session != null, supported and native, mission)
			if entry.session != null:
				assert_eq(entry.session._tick, 0)
		if (
			mission
			in [
				"iron_pass",
				"chalk_port",
				"hushed_gates",
				"bracken_rise",
				"tarn_orchards",
				"silver_quay",
				"river_ash",
				"troll_causeway",
				"saltbreak_pier",
				"harbor_refuge",
				"tarn_bridge",
				"floodgate_watch",
				"ferrymen_bank",
				"tarn_mill",
				"tidevault",
				"shale_beacon",
				"cargo_wall",
				"last_lock",
				"storm_breakwater",
				"tarn_crossroads"
			]
		):
			assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
			continue
		assert_true(SiegeSession.Defense.configuration(w, true).is_empty(), mission)
		var day := Day.new()
		assert_false(day.begin(p.battle, db, GEN), mission)
		if f.faction_id != "empire":
			refusals.faction += 1
		elif f.terrain != "pass":
			refusals.terrain += 1
		elif f.layout != "plain":
			refusals.layout += 1
		else:
			fail("Review new front " + mission)
		wet += int(w.water != null)
		hard += int(w.commander.hard)
	assert_eq(duplicate_levels, 6)
	assert_eq(total, 38)
	assert_eq(refusals, {"faction": 18, "terrain": 0, "layout": 0})
	assert_eq(wet, 6)
	assert_eq(hard, 15)


func test_weather_objective_layout_and_camp_are_not_interchangeable() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_true(SiegeSession.start_defense(w, GEN) == null)
	w.front.weather = "wind"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "winter"
	w.front.layout = "river"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.layout = "plain"
	w.front.objective = "hold"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "sortie"
	w.front.terrain = "ford"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.terrain = "pass"
	w.siege.machines[0].hp -= 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())


func test_iron_pass_veteran_sortie_matches_both_fronts_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var expected := _profile(db)
	if p == null or expected == null:
		fail("Could not prepare Iron Pass")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 10428)
	assert_eq(w.siege.fortress.gates.size(), 5)
	assert_eq(w.siege.ring_turrets.towers.size(), 9)
	assert_true(w.siege.fortress.segments[w.siege.fortress.gate_index].passable())
	assert_false(w.front.objective_met(w))
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Iron Pass requires the veteran sortie owner")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Iron Pass mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.main_section, 7)
				assert_eq(w.get_squad(15).formation, FormationDef.Kind.LOOSE)
				assert_eq(w.get_squad(16).assault_lane, 11)
				assert_eq(w.get_squad(22).assault_lane, 49)
				assert_eq(w.commander.spent, 2600)
				assert_eq(w.commander.west_spent, 1215)
			686:
				assert_eq(w.commander.plan.kind, AttackPlan.Kind.A)
			1371:
				assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(w.commander.main_section, 11)
				assert_eq(w.get_squad(49).assault_lane, 47)
			2190:
				assert_true(w.get_unit(64).withdrawing)
				assert_eq(w.get_unit(64).pos, w.get_squad(10).anchor)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2457)
	assert_true(w.player_captain_fell)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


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


func test_oath_pair_and_wheel() -> void:
	_pair("brass_gate")


func test_oath_unfunded_war_and_dread_reserve() -> void:
	_pair("daybreak")


func _pair(mission: String) -> void:
	var brass := mission == "brass_gate"
	var db := GameDB.load_default(20)
	var p := _story_profile(db, mission)
	var expected := _story_profile(db, mission)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 7557 if brass else 8179)
	assert_eq(d.escalation, 12 if brass else 13)
	assert_eq(d.oaths, AssaultDirector.HARD_OATHS)
	assert_eq(w.siege.incidents.barn_gold, 899 if brass else 0)
	d.oaths = AssaultDirector.Oath.DOUBLE_FRONT
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.oaths = AssaultDirector.HARD_OATHS
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Not admitted: " + mission)
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		var log := Diff.step(w, mission)
		if not owner.step():
			fail("Native step refused at tick %d" % tick)
			return
		var expected_words := rec.capture(w, GEN)
		var actual_words := owner.snapshot()
		if expected_words != actual_words:
			var difference := Diff.describe(expected_words, actual_words, log)
			fail(("%s mismatch at tick %d" % [mission, tick]) + ": " + difference)
			return
		match tick:
			1:
				assert_eq(d.captain_kinds.size(), 2)
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(15).def.id, &"war_captain" if brass else &"drill_captain")
				assert_eq(d.spent, 2390 if brass else 1620)
				if brass:
					assert_eq(w.get_squad(17).escort_id, 16)
					assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
					assert_eq(d.main_section, 8)
					assert_eq(d.ruses.target, 7)
				else:
					assert_eq(w.captain_squads.size(), 1)
					assert_eq(d.ruses.reserve_at, 361)
			361:
				if not brass:
					assert_eq(d.spent, 2305)
					assert_eq(w.get_squad(29).def.id, &"wight")
			686:
				assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(d.spent, 4760 if brass else 4575)
			1371:
				assert_eq(d.spent, 7210 if brass else 6945)
				assert_eq(d.west_spent, 3640)
				assert_eq(
					d.ruses.kind, AssaultRuses.Kind.NONE if brass else AssaultRuses.Kind.WHEEL
				)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2049 if brass else 2104)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_chalk_coastal_crossing_orders_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "chalk_port")
	var expected := _story_profile(db, "chalk_port")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 12736)
	assert_eq(d.escalation, 18)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.water.areas.size(), 3)
	assert_eq(w.front.camp_id, 1)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "wind"
	w.water.areas.reverse()
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas.reverse()
	var water := w.water
	w.water = null
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water = water
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Chalk Port not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Chalk Port mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.ECHELON)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.RESERVE)
				assert_eq(d.spent, 1705)
				assert_eq(d.west_spent, 1215)
				assert_eq(d.ruses.reserve_at, 361)
				assert_eq(d.main_section, 7)
				var mage := w.get_squad(23)
				assert_eq(mage.def.id, &"life_mage")
				assert_false(w.water.wet(mage.anchor, mage.def.radius))
			361:
				assert_eq(d.spent, 2275)
				assert_eq(d.ruses.reserve_gold, 0)
				for id: int in [24, 25]:
					assert_eq(w.get_squad(id).def.id, &"imperial_guard")
					assert_eq(w.get_squad(id).assault_lane, 9)
			615:
				var rider := w.get_unit(91)
				assert_eq(rider.slow_until, 655)
				assert_eq(rider.slow_factor, 0.52)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.DIAMOND)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.NONE)
				assert_eq(d.spent, 4875)
				assert_eq(d.west_spent, 2715)
			1371:
				assert_eq(d.ruses.kind, AssaultRuses.Kind.WHEEL)
				assert_eq(d.main_section, 9)
				assert_eq(d.spent, 7475)
				assert_eq(d.west_spent, 4220)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2318)
	assert_eq(w.siege.get_machine(w.front.camp_id).hp, 225)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_ford_rain_marshal_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "hushed_gates")
	var expected := _story_profile(db, "hushed_gates")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 15044)
	assert_eq(d.escalation, 20)
	assert_eq(w.siege.fortress.gates.size(), 4)
	assert_eq(w.water.areas.size(), 2)
	assert_eq(w.front.camp_id, -1)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_eq(w.front.visibility(), 1.0)
	w.front.weather = "wind"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.weather = "rain"
	w.front.objective = "sortie"
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.front.objective = "commander"
	w.siege.incidents.barn_bandits = false
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = true
	w.water.areas.reverse()
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water.areas.reverse()
	var water := w.water
	w.water = null
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.water = water
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Hushed Gates not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Hushed Gates mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.SPADE)
				assert_eq(d.ruses.kind, AssaultRuses.Kind.NONE)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 2650)
				assert_eq(d.west_spent, 1215)
				assert_eq(w.front.boss_squad, 13)
				var chief := w.get_squad(w.front.boss_squad)
				assert_eq(chief.def.id, &"imperial_marshal")
				assert_eq(chief.assault_lane, 7)
				assert_false(chief.enraged)
			319:
				assert_eq(w.get_unit(115).hp, 363)
			320:
				assert_eq(w.get_unit(115).hp, 364)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.LINE)
				assert_eq(d.spent, 5425)
				assert_eq(d.west_spent, 2550)
				assert_eq(w.front.boss_squad, 13)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.ECHELON)
				assert_eq(d.main_section, 8)
				assert_eq(d.spent, 8625)
				assert_eq(d.west_spent, 4340)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2232)
	assert_eq(w.get_winner(), 1)
	assert_true(w.get_squad(w.front.boss_squad) != null)
	_marshal_receipt(day, p, db)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func _marshal_receipt(day: Day, profile: StoryProfile, db: GameDB) -> void:
	# Take the genuine owner receipt and leave just the original marshal
	# alive. Lost slots are not renumbered when _army compacts the world.
	var owner := day.session
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.boss_squad, 13)
	var troops: PackedInt64Array = r.troops
	for i in range(0, troops.size(), 4):
		if troops[i] != r.boss_squad:
			troops[i + 2] = 0
	r.troops = troops
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	assert_true(day._army(world, r))
	assert_eq(world.squads.size(), 1)
	assert_eq(world.squads[0].id, 13)
	r.boss_squad = 14
	assert_false(Day.DefenseDay._camp(world, r, owner._types))
	r.boss_squad = 13
	r.boss_fell = true
	assert_false(Day.DefenseDay._camp(world, r, owner._types))
	r.boss_fell = false
	assert_true(Day.DefenseDay._camp(world, r, owner._types))
	assert_eq(world.front.boss_squad, 13)


func test_evac_dual_columns_and_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _story_profile(db, "bracken_rise")
	var expected := _story_profile(db, "bracken_rise")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 9274)
	assert_eq(d.escalation, 14)
	assert_eq(w.siege.fortress.gates.size(), 5)
	assert_eq(w.siege.incidents.barn_gold, 884)
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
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
		fail("Bracken Rise not admitted")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Bracken Rise mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.A)
				assert_eq(d.main_section, 7)
				assert_eq(d.spent, 2550)
				assert_eq(d.west_spent, 1150)
				assert_eq(w.get_squad(15).escort_id, 14)
				for id: int in [25, 26]:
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
				assert_eq(d.plan.kind, AttackPlan.Kind.LINE)
				assert_eq(d.spent, 5000)
				assert_eq(d.west_spent, 2460)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.T)
				assert_eq(d.spent, 7670)
				assert_eq(d.west_spent, 3760)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3185)
	var r: Dictionary = owner._native.call(&"receipt", GEN, owner._tick)
	assert_eq(r.evacuated, 16)
	var original := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	r.evacuated = 17
	assert_false(Day.DefenseDay._camp(original, r, owner._types))
	r.winner = 0
	r.evacuated = 4
	assert_false(Day.DefenseDay._camp(original, r, owner._types))
	r.erase("evacuated")
	assert_false(Day.DefenseDay._camp(original, r, owner._types))
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
