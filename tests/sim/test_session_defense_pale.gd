extends TestCase
## Veteran adaptation; verify campaign, not just a hand-made recruit wave.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33041
const ROUTE := ["raven_keep", "salt_road", "white_mill", "linden_gate", "cinder_yard"]

const ASH := ROUTE + ["pale_bridge", "bellfoundry"]
const NEEDLE := ASH + ["ash_citadel", "torch_vale", "marrow_gate", "drum_keep"]


static func predecessors(mission: String) -> Array:
	match mission:
		"needle_fort":
			return NEEDLE
		"torch_vale":
			return NEEDLE.slice(0, 8)
		"marrow_gate":
			return NEEDLE.slice(0, 9)
		"brass_gate":
			return NEEDLE + ["needle_fort"]
		"fen_sunken_road":
			return predecessors("black_sluice") + ["black_sluice"]
		"black_sluice":
			return predecessors("fen_bell") + ["fen_bell"]
		"fen_bell":
			return predecessors("silt_well") + ["silt_well"]
		"crown_gate":
			return predecessors("troll_causeway") + ["troll_causeway"]
		"reed_refuge":
			return predecessors("fen_lantern") + ["fen_lantern"]
		"fen_lantern":
			return predecessors("last_lock") + ["last_lock"]
		"silt_well":
			return predecessors("last_lock") + ["last_lock", "fen_lantern", "reed_refuge"]
		"last_lock":
			return predecessors("tarn_crossroads") + ["tarn_crossroads"]
		"tarn_crossroads":
			return predecessors("tarn_orchards") + ["tarn_orchards"]
		"tarn_orchards":
			return predecessors("floodgate_watch") + ["floodgate_watch"]
		"dawn_citadel":
			return predecessors("hearthward") + ["hearthward"]
		"bracken_rise":
			return predecessors("daybreak") + ["daybreak"]
		"hushed_gates":
			return predecessors("chalk_port") + ["chalk_port", "silver_quay"]
		"ferrymen_bank":
			return predecessors("tarn_bridge") + ["tarn_bridge"]
		"tarn_mill":
			return predecessors("ferrymen_bank") + ["ferrymen_bank"]
		"floodgate_watch":
			return predecessors("tarn_mill") + ["tarn_mill"]
		"tarn_bridge":
			return predecessors("troll_causeway") + ["troll_causeway", "crown_gate", "last_ember"]
		"burnt_gatehouse":
			return predecessors("snowbound_road") + ["snowbound_road"]
		"snowbound_road":
			return predecessors("dawn_outwork") + ["dawn_outwork"]
		"hearthward":
			return predecessors("ashwatch_pass") + ["ashwatch_pass"]
		"ashwatch_pass":
			return predecessors("burnt_gatehouse") + ["burnt_gatehouse"]
		"dawn_outwork":
			return predecessors("storm_breakwater") + ["storm_breakwater"]
		"storm_breakwater":
			return predecessors("cargo_wall") + ["cargo_wall"]
		"cargo_wall":
			return predecessors("shale_beacon") + ["shale_beacon"]
		"shale_beacon":
			return predecessors("tidevault") + ["tidevault"]
		"tidevault":
			return predecessors("harbor_refuge") + ["harbor_refuge"]
		"harbor_refuge":
			return predecessors("saltbreak_pier") + ["saltbreak_pier"]
		"saltbreak_pier":
			return predecessors("chalk_port") + ["winter_road", "pale_bastion"]
		"troll_causeway":
			return predecessors("river_ash") + ["river_ash"]
		"river_ash":
			return predecessors("hushed_gates") + ["hushed_gates", "broken_belfry"]
		"silver_quay":
			return predecessors("chalk_port") + ["chalk_port"]
		"chalk_port":
			return predecessors("hollow_bank") + ["hollow_bank"]
		"hollow_bank":
			return predecessors("orchard_camp") + ["orchard_camp"]
		"orchard_camp":
			return predecessors("bracken_rise") + ["bracken_rise", "iron_pass"]
		"daybreak":
			return NEEDLE + ["needle_fort", "brass_gate"]
		"drum_keep":
			return NEEDLE.slice(0, 10)
		"bellfoundry":
			return ROUTE + ["pale_bridge"]
		"ash_citadel":
			return ASH
	return ROUTE


func _profile(db: GameDB, mission := "pale_bridge") -> StoryProfile:
	var p := StoryProfile.new()
	p.completed = PackedStringArray(predecessors(mission))
	if p.prepare(db, mission) == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func test_veteran_without_front_still_needs_a_verified_route() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_false(SiegeSession.Defense.configuration(w, true).is_empty())
	assert_true(SiegeSession.start_defense(w, GEN) == null)
	w.commander.oaths = 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.commander.oaths = 0
	w.commander.escalation += 1
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())


func test_pale_bridge_veteran_matches_both_fronts_and_settlement() -> void:
	_verify_veteran("pale_bridge")


func _verify_veteran(mission: String) -> void:
	var needle := mission == "needle_fort"
	var db := GameDB.load_default(20)
	var p := _profile(db, mission)
	var expected := _profile(db, mission)
	if p == null or expected == null:
		fail("Could not prepare " + mission)
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 7246 if needle else 3825)
	assert_eq(w.siege.catapult_quota.cap, 1)
	assert_eq(w.commander.escalation, 11 if needle else 5)
	assert_true(w.front == null)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail(mission + " requires the veteran owner")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("%s mismatch at tick %d" % [mission, tick])
			return
		match tick:
			1:
				assert_eq(w.commander.main_section, 7)
				assert_eq(w.get_squad(13).def.id, &"sapper")
				assert_eq(w.get_squad(14).def.id, &"sapper")
				assert_eq(w.get_squad(20 if needle else 19).def.id, &"medic")
				if needle:
					assert_eq(w.siege.ring_turrets.towers.size(), 7)
					assert_eq(w.get_squad(26).def.id, &"life_mage")
					assert_eq(w.get_squad(27).def.id, &"bone_guard")
				assert_eq(w.siege.get_machine(7).profile.id, &"catapult")
				assert_eq(w.siege.get_machine(13 if needle else 12).profile.id, &"ram")
				assert_eq(w.commander.spent, 2365 if needle else 2105)
				assert_eq(w.commander.west_spent, 1160 if needle else 940)
			686:
				assert_eq(
					w.commander.plan.kind, AttackPlan.Kind.T if needle else AttackPlan.Kind.CRESCENT
				)
				if not needle:
					assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(w.siege.get_machine(14 if needle else 13).profile.id, &"ballista")
			1371:
				assert_eq(
					w.commander.plan.kind, AttackPlan.Kind.LINE if needle else AttackPlan.Kind.SPADE
				)
				assert_eq(w.commander.main_section, 11 if needle else 9)
				assert_eq(w.commander.spent, 7085 if needle else 6410)
				assert_eq(w.commander.west_spent, 3540 if needle else 3080)
			2344:
				assert_eq(w.siege.get_machine(19).target_section, 53)
				assert_eq(w.siege.get_machine(19).pos, Vector2(-70, 626))
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2170 if needle else 2447)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_bell_shield_escort_and_formation_transitions() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db, "bellfoundry")
	var expected := _profile(db, "bellfoundry")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 4136)
	assert_eq(w.commander.escalation, 6)
	assert_eq(w.siege.incidents.barn_gold, 964)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Bellfoundry requires shield captain, escort and delayed reserve")
		return
	var rec := Recorder.new()
	var owner := day.session
	var d := w.commander
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Bellfoundry mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(d.captain_kinds, [&"shield_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(14).def.id, &"swordsman")
				assert_eq(w.get_squad(13).lane_offset, Vector2(19, 0))
				assert_eq(w.get_squad(16).lane_offset, Vector2.ZERO)
				assert_eq(d.plan.kind, AttackPlan.Kind.COLUMN)
				assert_eq(d.spent, 1390)
			239:
				assert_eq(w.get_unit(109).hp, 108)
			240:
				# The freshly bought infirmary works before the second day.
				assert_eq(w.get_unit(109).hp, 109)
			361:
				assert_eq(d.ruses.reserve_gold, 0)
				assert_eq(w.get_squad(26).def.id, &"crossbowman")
				assert_eq(d.spent, 1820)
			686:
				assert_eq(d.plan.kind, AttackPlan.Kind.ECHELON)
				assert_eq(w.get_squad(30).lane_offset, Vector2(45, -210))
				assert_eq(w.get_squad(37).lane_offset, Vector2(111, -105))
				assert_eq(d.spent, 4050)
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.LINE)
				assert_eq(d.main_section, 11)
				assert_eq(d.spent, 6340)
				assert_eq(d.west_spent, 3180)
			1799:
				# At the next director pass only the wounded straggler
				# remains outside. It must no longer keep the file at full pace.
				var rear := w.siege.fortress.ring.rear_x
				assert_true(w.get_unit(278).withdrawing)
				assert_true(w.get_unit(278).pos.x < rear)
				assert_true(w.get_unit(274).pos.x >= rear)
				var militia := w.get_squad(41)
				assert_false(SquadRouting.uses_narrow_gate(w, militia, militia.intent_point))
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2442)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
