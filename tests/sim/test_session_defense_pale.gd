extends TestCase
## Veteran adaptation; verify campaign, not just a hand-made recruit wave.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const GEN := 33041
const ROUTE := ["raven_keep", "salt_road", "white_mill", "linden_gate", "cinder_yard"]


func _profile(db: GameDB) -> StoryProfile:
	var p := StoryProfile.new()
	p.completed = PackedStringArray(ROUTE)
	if p.prepare(db, "pale_bridge") == null:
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
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var expected := _profile(db)
	if p == null or expected == null:
		fail("Could not prepare Pale Bridge")
		return
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_eq(w.rng_seed, 3825)
	assert_eq(w.siege.catapult_quota.cap, 1)
	assert_eq(w.commander.escalation, 5)
	assert_true(w.front == null)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Pale Bridge requires the veteran owner")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Pale Bridge mismatch at tick %d" % tick)
			return
		match tick:
			1:
				assert_eq(w.commander.main_section, 7)
				assert_eq(w.get_squad(13).def.id, &"sapper")
				assert_eq(w.get_squad(14).def.id, &"sapper")
				assert_eq(w.get_squad(19).def.id, &"medic")
				assert_eq(w.siege.get_machine(7).profile.id, &"catapult")
				assert_eq(w.siege.get_machine(12).profile.id, &"ram")
				assert_eq(w.commander.spent, 2105)
				assert_eq(w.commander.west_spent, 940)
			686:
				assert_eq(w.commander.plan.kind, AttackPlan.Kind.CRESCENT)
				assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
				assert_eq(w.siege.get_machine(13).profile.id, &"ballista")
			1371:
				assert_eq(w.commander.plan.kind, AttackPlan.Kind.SPADE)
				assert_eq(w.commander.main_section, 9)
				assert_eq(w.commander.spent, 6410)
				assert_eq(w.commander.west_spent, 3080)
			2344:
				assert_eq(w.siege.get_machine(19).target_section, 53)
				assert_eq(w.siege.get_machine(19).pos, Vector2(-70, 626))
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 2447)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
