extends TestCase
## Normal recruit campaign defense, without a reserve or escort StoryOpening.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Controls = preload("res://tests/sim/test_session_defense.gd")
const GEN := 22131


func _profile(db: GameDB) -> StoryProfile:
	var profile := StoryProfile.new()
	profile.completed.append("linden_gate")
	if (
		profile.prepare(db, "cinder_yard") == null
		or not CampaignBattle.begin(profile.battle, false)
	):
		return null
	return profile


func test_battle_without_opening_matches_both_purses_and_every_tick() -> void:
	var db := Lean.load_db()
	var campaign := _profile(db)
	var expected := _profile(db)
	if campaign == null or expected == null:
		fail("Could not prepare Cinder Yard")
		return
	var state := campaign.battle
	var reference := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	reference.native = null
	reference.grid.target_mirror = null
	reference.soldier_batch = null
	assert_true(reference.validate().is_empty())
	assert_true(reference.opening == null)
	assert_eq(reference.rng_seed, 3203)
	assert_eq(reference.commander.escalation, 1)
	var trial := Day.new()
	var admitted := trial.begin(state, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Cinder Yard rejected")
		return
	var owner := trial.session
	var rec := Recorder.new()
	assert_true(owner.snapshot() == rec.capture(reference, GEN))
	var planned: PackedInt64Array = owner.frame().get("first_wave", PackedInt64Array())
	var observed := PackedInt64Array()
	var checker := Controls.new()
	reference.step(
		func(tag: StringName) -> void:
			if tag == &"director":
				observed.append_array(checker._plan(reference))
	)
	assert_empty(checker.failures)
	assert_true(planned == observed)
	assert_eq(reference.commander.spent, 2045)
	assert_eq(reference.commander.west_spent, 970)
	assert_eq(reference.commander.main_section, 9)
	assert_eq(reference.allied_squads(1).size(), 11)
	if not owner.step() or rec.capture(reference, GEN) != owner.snapshot():
		fail("First wave differs")
		return
	for tick in range(2, reference.siege.assault_end + 1):
		reference.step()
		if not owner.step() or rec.capture(reference, GEN) != owner.snapshot():
			fail("Cinder Yard mismatch at tick %d" % tick)
			return
		if reference.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(reference.tick, 2766)
	assert_eq(reference.commander.waves, 3)
	assert_eq(reference.supplies.kills, 115)
	assert_eq(reference.get_winner(), 1)
	var receipt: Dictionary = owner._native.call(&"receipt", GEN, reference.tick)
	assert_false(receipt.is_empty())
	assert_false(receipt.has("opening_complete"))
	assert_true(reference.opening == null)
	assert_true(CampaignBattle.settle(expected.battle, reference))
	assert_true(trial.settle(state, GEN))
	assert_false(trial.settle(state, GEN))
	assert_true(StoryCodec.encode(campaign) == StoryCodec.encode(expected))


func test_existing_invalid_opening_is_not_treated_as_absent() -> void:
	var db := Lean.load_db()
	var campaign := _profile(db)
	if campaign == null:
		fail("Could not prepare Cinder Yard")
		return
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(campaign.battle, db))
	assert_true(SiegeSession.Defense.configuration(world, true).has("ring"))
	assert_true(SiegeSession.start_defense(world, GEN) == null)
	assert_false(Day.new().begin(campaign.battle, db, GEN, world))
	world.opening = StoryOpening.new()
	world.opening.kind = "escort"
	world.opening.deadline = 1800
	world.opening.needed = 1800
	world.opening.radius = 110
	var before := world.checksum()
	assert_true(SiegeSession.Defense.configuration(world, true).is_empty())
	assert_true(SiegeSession._begin_defense(world, GEN, true) == null)
	assert_eq(world.tick, 0)
	assert_eq(world.checksum(), before)


## Admission is by mechanics: a neighbouring route whose rules the owner
## supports is admitted without a per-scene opt-in, and admission never
## touches the campaign.
func test_neighbor_with_supported_rules_is_admitted_by_mechanics() -> void:
	var db := Lean.load_db()
	var profile := StoryProfile.new()
	profile.completed.append("salt_road")
	var state := profile.prepare(db, "white_mill")
	if state == null or not CampaignBattle.begin(state, false):
		fail("Could not prepare neighboring defense")
		return
	var before := StoryCodec.encode(profile)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(world.opening == null)
	assert_true(SiegeSession.Defense.configuration(world, true).has("ring"))
	assert_true(SiegeSession.Defense.configuration(world).is_empty())
	var day := Day.new()
	var admitted := day.begin(state, db, GEN)
	assert_true(StoryCodec.encode(profile) == before)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	assert_true(admitted, "supported rules are admitted without a scene list")


func test_linden_sapper_continues_until_next_decision_and_settles() -> void:
	var db := Lean.load_db()
	var profile := StoryProfile.new()
	var expected := StoryProfile.new()
	for campaign in [profile, expected] as Array[StoryProfile]:
		campaign.completed.append("white_mill")
		if (
			campaign.prepare(db, "linden_gate") == null
			or not CampaignBattle.begin(campaign.battle, false)
		):
			fail("Could not prepare Linden Gate")
			return
	var reference := BattleSetup.from_replay(db, CampaignBattle.scenario(expected.battle, db))
	reference.native = null
	reference.grid.target_mirror = null
	reference.soldier_batch = null
	var trial := Day.new()
	assert_false(trial.begin(profile.battle, db, GEN, reference))
	var admitted := trial.begin(profile.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Linden Gate requires a rebuilt owner with the sapper cadence fix")
		return
	var rec := Recorder.new()
	var owner := trial.session
	var walked := 0
	assert_true(rec.capture(reference, GEN) == owner.snapshot())
	for tick in range(1, reference.siege.assault_end + 1):
		reference.step()
		if not owner.step() or rec.capture(reference, GEN) != owner.snapshot():
			fail("Linden Gate mismatch at tick %d" % tick)
			return
		# Entering trap range on an act tick must not interrupt the ladder route.
		var s := reference.get_squad(24)
		if tick in range(1400, 1700) and s != null and s.thought_tick < tick:
			assert_eq(s.def.id, &"sapper")
			walked += int(s.anchor.y < s.prev_anchor.y)
		if reference.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(walked > 0, "the sapper walks on between two decisions")
	assert_eq(reference.tick, 2793)
	assert_true(CampaignBattle.settle(expected.battle, reference))
	assert_true(trial.settle(profile.battle, GEN))
	assert_false(trial.settle(profile.battle, GEN))
	assert_true(StoryCodec.encode(profile) == StoryCodec.encode(expected))
