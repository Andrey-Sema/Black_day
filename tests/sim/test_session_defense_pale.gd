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
			return (
				predecessors("hushed_gates")
				+ [
					"hushed_gates",
					"broken_belfry",
					"river_ash",
					"troll_causeway",
					"crown_gate",
					"last_ember",
					"tarn_bridge",
					"ferrymen_bank",
					"tarn_mill",
					"floodgate_watch"
				]
			)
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
			return (
				NEEDLE
				+ [
					"needle_fort",
					"brass_gate",
					"daybreak",
					"bracken_rise",
					"iron_pass",
					"orchard_camp",
					"hollow_bank"
				]
			)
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


func test_needle_fort_three_gates_and_t_formation() -> void:
	_verify_veteran("needle_fort")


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


func test_marrow_ordered_escorts_and_three_delayed_releases() -> void:
	var mission := "marrow_gate"
	var db := GameDB.load_default(20)
	var p := _profile(db, mission)
	var expected := _profile(db, mission)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 6002)
	assert_eq(d.escalation, 9)
	assert_eq(d.oaths, 0)
	assert_eq(w.siege.incidents.barn_gold, 0)
	d.oaths = AssaultDirector.Oath.DOUBLE_FRONT
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.oaths = 0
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
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("%s mismatch at tick %d" % [mission, tick])
			return
		match tick:
			1:
				assert_eq(d.captain_kinds, [&"war_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(d.spent, 1510)
				assert_eq(d.ruses.reserve_at, 361)
			361:
				assert_eq(d.spent, 2160)
			1046:
				assert_eq(d.spent, 4400)
			1731:
				assert_eq(d.spent, 6640)
				assert_eq(d.west_spent, 3340)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2108)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_double_torch_shield_and_clover() -> void:
	_double("torch_vale")


func test_double_drum_pincer_and_split() -> void:
	_double("drum_keep")


func _double(mission: String) -> void:
	var torch := mission == "torch_vale"
	var db := GameDB.load_default(20)
	var p := _profile(db, mission)
	var expected := _profile(db, mission)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var d := w.commander
	assert_eq(w.rng_seed, 5380 if torch else 6624)
	assert_eq(d.oaths, AssaultDirector.Oath.DOUBLE_FRONT)
	assert_eq(d.escalation, 8 if torch else 10)
	d.oaths = 0
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	d.oaths = AssaultDirector.Oath.DOUBLE_FRONT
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
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("%s mismatch at tick %d" % [mission, tick])
			return
		match tick:
			1:
				assert_eq(d.plan.kind, AttackPlan.Kind.W if torch else AttackPlan.Kind.PINCER)
				assert_eq(d.spent, 2170 if torch else 2300)
				if torch:
					assert_eq(w.get_squad(15).escort_id, 14)
				else:
					assert_eq(w.get_squad(13).lane_offset, Vector2(45, -185))
					assert_eq(w.get_squad(20).lane_offset, Vector2(45, 155))
			686:
				assert_eq(d.spent, 4345 if torch else 4570)
				assert_eq(d.plan.kind, AttackPlan.Kind.CLOVER if torch else AttackPlan.Kind.W)
				if torch:
					assert_eq(w.get_squad(35).lane_offset, Vector2(265, 270))
			1371:
				assert_eq(d.plan.kind, AttackPlan.Kind.PINCER if torch else AttackPlan.Kind.CLOVER)
				assert_eq(d.main_section, 11)
				assert_eq(d.spent, 6510 if torch else 6855)
				assert_eq(d.west_spent, 3260 if torch else 3420)
				if not torch:
					assert_eq(d.ruses.kind, AssaultRuses.Kind.SPLIT)
					assert_eq(d.ruses.machines.size(), 6)
					assert_eq(d.ruses.squads.size(), 8)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2109 if torch else 2073)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_double_funded_and_unfunded_flank_are_atomic() -> void:
	# Controlled purchase probes only. Do not mark these inputs as
	# campaign entries or change authored prices/budgets to fit a wave.
	var db := GameDB.load_default(20)
	for ladders: int in [1, 3]:
		var p := _profile(db, "drum_keep")
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
		w.siege.traps.clear()
		w.commander.extra_ladders = ladders
		var owner := SiegeSession._begin_defense(w, GEN, true)
		if not NativeBridge.enabled or not NativeBridge.available():
			assert_true(owner == null)
			continue
		if owner == null:
			fail("Missing purchase probe with %d ladders" % ladders)
			return
		w.step()
		assert_true(owner.step())
		assert_true(Recorder.new().capture(w, GEN) == owner.snapshot())
		var flank := w.commander.alternate_front(w)
		var members: Array[StringName] = []
		for squad in w.squads:
			if squad.team == 1 and squad.assault_lane == flank:
				members.append(squad.def.id)
		assert_eq(flank, 11)
		assert_eq(w.commander.spent, 2285 if ladders == 1 else 2225)
		if ladders == 1:
			assert_eq(members, [&"spearman", &"rondashier", &"crossbowman"])
		else:
			assert_empty(members)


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


func test_ash_reserve_reselects_lane_and_spends_once() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db, "ash_citadel")
	var expected := _profile(db, "ash_citadel")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 4758)
	assert_eq(w.commander.escalation, 7)
	assert_eq(w.siege.incidents.barn_gold, 892)
	w.siege.incidents.barn_bandits = true
	assert_true(SiegeSession.Defense.configuration(w, true).is_empty())
	w.siege.incidents.barn_bandits = false
	var day := Day.new()
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Ash Citadel needs delayed veteran reserves")
		return
	var rec := Recorder.new()
	var owner := day.session
	var d := w.commander
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		if tick == 1830:
			# Long-range hits, not only casualties, change this sapper's
			# route. No change to tower damage, health or the reference.
			var squad := w.get_squad(14)
			var point := squad.intent_point
			var straight := w.siege.fortress.ground_goal(squad.anchor, point, squad.def.radius)
			var plain := w.siege.works.detour(squad.anchor, straight, squad.def.radius)
			assert_eq(plain, Vector2(1190, 617))
			assert_eq(w.siege.anchor_goal(squad, point), Vector2(1190, 693))
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Ash Citadel mismatch at tick %d" % tick)
			return
		match tick:
			1, 360:
				assert_eq(d.spent, 1520)
				assert_eq(d.ruses.reserve_gold, 651)
				assert_eq(d.ruses.reserve_at, 361)
				assert_eq(w.get_squad(25).def.id, &"frost_mage")
			361, 362:
				assert_eq(d.spent, 2170)
				assert_eq(d.ruses.reserve_gold, 0)
				assert_eq(w.get_squad(27).def.id, &"crossbowman")
			686, 1045:
				assert_eq(d.spent, 3620)
				assert_eq(d.ruses.reserve_gold, 652)
				assert_eq(d.ruses.reserve_at, 1046)
				assert_eq(d.plan.kind, AttackPlan.Kind.A)
			1046, 1047:
				assert_eq(d.spent, 4270)
				assert_eq(d.ruses.reserve_gold, 0)
				assert_eq(w.get_squad(43).def.id, &"crossbowman")
			1371:
				assert_eq(d.main_section, 9)
				assert_eq(d.spent, 6435)
				assert_eq(d.west_spent, 3260)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2274)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_gate_orders_precede_both_opening_and_later_wave_purchases() -> void:
	_gate_journal({1: 9, 686: 56}, 690)


func test_needle_west_detour_sees_approach_losses() -> void:
	_gate_journal({1: 9, 5: 16, 9: 56}, 915)


func _gate_journal(cycles: Dictionary[int, int], through: int) -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var p := _profile(db, "needle_fort")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var day := Day.new()
	if not day.begin(p.battle, db, GEN):
		fail("Needle day rejected")
		return
	var rec := Recorder.new()
	var owner := day.session
	const A = SiegeCommand.Action
	const C = SiegeSession.Command
	var actions: Array[SiegeCommand.Action] = [
		A.OPEN_GATE, A.LOWER_GRATE, A.RAISE_GRATE, A.CLOSE_GATE
	]
	var commands := [C.OPEN, C.LOWER, C.RAISE, C.CLOSE]
	# East on wave 1 changes main, formation and troop mix. West on wave 2
	# changes the rear purchases; refusing a bad order must not spend either purse.
	var begin := 1
	for tick in range(1, through + 1):
		var packet := PackedInt64Array()
		if cycles.has(tick):
			begin = tick
		var index := tick - begin
		if index < 4:
			var gate := cycles[begin]
			if index == 0:
				assert_false(owner.step(PackedInt64Array([C.OPEN, -1])))
				assert_true(rec.capture(w, GEN) == owner.snapshot())
			assert_true(w.queue_command(SiegeCommand.create(tick, actions[index], gate)))
			packet = PackedInt64Array([commands[index], gate])
		if tick == 912:
			# The rear militia's direct lane now crosses a tower. A casualty
			# north of the gate changes its detour before any bodies push.
			var squad := w.get_squad(38)
			var point := squad.intent_point
			var straight := w.siege.fortress.ground_goal(squad.anchor, point, squad.def.radius)
			var plain := w.siege.works.detour(squad.anchor, straight, squad.def.radius)
			assert_eq(plain, Vector2(-2, 809))
			assert_eq(w.siege.anchor_goal(squad, point), Vector2(-78, 885))
		w.step()
		if not owner.step(packet) or rec.capture(w, GEN) != owner.snapshot():
			fail("Wave order mismatch at tick %d" % tick)
			return
		if tick == 1:
			assert_eq(w.commander.main_section, 9)
			assert_eq(w.commander.spent, 2340)
			assert_eq(w.units.size(), 175)
		if tick == 686 and cycles.has(tick):
			assert_true(w.siege.fortress.segment(56).passable())
			assert_eq(w.commander.waves, 2)
			assert_eq(w.commander.spent, 4710)
			assert_eq(w.commander.west_spent, 2340)
	assert_eq(owner.frame().commands, cycles.size() * 4)
