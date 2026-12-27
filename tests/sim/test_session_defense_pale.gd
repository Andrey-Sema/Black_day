extends TestCase
## Veteran adaptation; verify campaign, not just a hand-made recruit wave.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33041
const ROUTE := ["raven_keep", "salt_road", "white_mill", "linden_gate", "cinder_yard"]


static func predecessors(mission: String) -> Array:
	if mission == "bellfoundry":
		return ROUTE + ["pale_bridge"]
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


## The story admits its veteran scene by any route (SiegeSessionHard.fits); a veteran morning
## outside the story still needs the authored one.
func test_veteran_without_front_needs_a_verified_route_only_outside_the_story() -> void:
	var db := Lean.load_db()
	var p := _profile(db)
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	assert_true(w.commander.vigor_level >= 0, "a battle of the story")
	assert_true(SiegeSession.start_defense(w, GEN) == null)
	var story := w.commander.vigor_level
	for level: int in [story, -1]:
		w.commander.vigor_level = level
		w.commander.oaths = 0
		w.commander.escalation = 5
		assert_false(SiegeSession.Defense.configuration(w, true).is_empty(), "authored route")
		w.commander.oaths = AssaultDirector.Oath.DOUBLE_FRONT
		assert_eq(SiegeSession.Defense.configuration(w, true).is_empty(), level < 0, "oath")
		w.commander.oaths = 0
		w.commander.escalation = 6
		assert_eq(SiegeSession.Defense.configuration(w, true).is_empty(), level < 0, "route")


func test_pale_bridge_veteran_matches_both_fronts_and_settlement() -> void:
	_verify_veteran("pale_bridge")


func _verify_veteran(mission: String) -> void:
	var needle := mission == "needle_fort"
	var db := Lean.load_db()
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
	var seen := {"plans": {}}
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("%s mismatch at tick %d" % [mission, tick])
			return
		if tick == 1:
			assert_eq(w.commander.main_section, 7)
			assert_eq(w.get_squad(13).def.id, &"sapper")
			assert_eq(w.get_squad(14).def.id, &"sapper")
			if needle:
				assert_eq(w.siege.ring_turrets.towers.size(), 7)
				assert_eq(w.get_squad(26).def.id, &"life_mage")
				assert_eq(w.get_squad(27).def.id, &"bone_guard")
		_note(w, seen)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2170 if needle else 3528)
	assert_true(w.commander.spent > 0 and w.commander.west_spent > 0, "both fronts pay")
	for kind: String in ["catapult", "ram", "ballista", "ladder", "medic", "west engine"]:
		assert_true(seen.has(kind), kind)
	assert_true((seen["plans"] as Dictionary).size() >= 3, "the drill changes with the waves")
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


## Plans, engines and helpers of the attack, whenever they come.
func _note(w: SimWorld, seen: Dictionary) -> void:
	if w.tick % 5 != 0:
		return
	(seen["plans"] as Dictionary)[w.commander.plan.kind] = true
	for machine in w.siege.machines:
		seen[String(machine.profile.id)] = true
		if w.siege.fortress.west_section(machine.target_section):
			seen["west engine"] = true
	for squad in w.squads:
		if squad.team == 1 and squad.def.id == &"medic":
			seen["medic"] = true
		if squad.team == 1 and squad.escort_id > 0:
			seen["escort"] = true
	for unit in w.units:
		if unit.withdrawing and unit.team == 1:
			seen["straggler"] = true


func test_bell_shield_escort_and_formation_transitions() -> void:
	var db := Lean.load_db()
	var p := _profile(db, "bellfoundry")
	var expected := _profile(db, "bellfoundry")
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 4136)
	assert_eq(w.commander.escalation, 6)
	assert_eq(w.siege.incidents.barn_gold, 2938)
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
	var reserve_spent := false
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	var seen := {"plans": {}}
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Bellfoundry mismatch at tick %d" % tick)
			return
		_note(w, seen)
		reserve_spent = reserve_spent or d.ruses.reserve_gold == 0
		match tick:
			1:
				assert_eq(d.captain_kinds, [&"shield_captain"])
				assert_eq(w.get_squad(15).escort_id, 14)
				assert_eq(w.get_squad(14).def.id, &"swordsman")
				assert_eq(w.get_squad(13).lane_offset, Vector2(19, 0))
				assert_eq(w.get_squad(16).lane_offset, Vector2.ZERO)
				assert_eq(d.plan.kind, AttackPlan.Kind.COLUMN)
				assert_eq(d.spent, 1390)
				assert_true(d.ruses.reserve_gold > 0, "a reserve is held back")
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3243)
	assert_true(reserve_spent, "the delayed reserve comes")
	assert_true(seen.has("escort") and seen.has("straggler"))
	assert_true((seen["plans"] as Dictionary).size() >= 3, "the drill changes with the waves")
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
