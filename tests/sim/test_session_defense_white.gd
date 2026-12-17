extends TestCase
## Purse routes: round-trip each legal predecessor chain before beginning the battle.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://src/core/siege_checked_state.gd")
const Diff = preload("res://tests/sim/checked_snapshot_difference.gd")
const GEN := 22141


func _profile(db: GameDB, mission := "white_mill") -> StoryProfile:
	var p := StoryProfile.new()
	p.completed.append("raven_keep")
	if mission == "white_mill":
		p.completed.append("salt_road")
	if p.prepare(db, mission) == null:
		return null
	p = StoryCodec.decode(StoryCodec.encode(p), db)
	if p == null or not CampaignBattle.begin(p.battle, false):
		return null
	return p


func _reference(db: GameDB, p: StoryProfile) -> SimWorld:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(p.battle, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	return w


func test_column_and_wheel_after_ladder_match_and_settle() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	var expected := _profile(db)
	if p == null or expected == null:
		fail("Could not prepare White Mill")
		return
	var w := _reference(db, expected)
	assert_eq(w.commander.escalation, 2)
	assert_eq(w.rng_seed, 1959)
	assert_eq(w.siege.incidents.barn_gold, 1004)
	assert_true(w.siege.incidents.barn_bandits)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("White Mill needs an owner with armed barn support")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	for tick in range(1, w.siege.assault_end + 1):
		var log := Diff.step(w, "white_mill")
		if not owner.step():
			fail("Native step refused at tick %d" % tick)
			return
		var expected_words := rec.capture(w, GEN)
		var actual_words := owner.snapshot()
		if expected_words != actual_words:
			var difference := Diff.describe(expected_words, actual_words, log)
			fail(("White Mill mismatch at tick %d" % tick) + ": " + difference)
			return
		match tick:
			669:
				assert_true(w.get_squad(21).think_now)
			686:
				assert_eq(w.commander.plan.kind, AttackPlan.Kind.COLUMN)
			1194:
				assert_eq(w.get_squad(13).thought_tick, tick)
			1371:
				assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.WHEEL)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3255)
	assert_false(w.siege.incidents.barn_taken)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))


func test_barn_pays_once_and_ambush_matches_every_tick() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db)
	if p == null:
		fail("Could not prepare White Mill")
		return
	var w := _reference(db, p)
	var inc := w.siege.incidents
	var s := w.get_squad(9)
	assert_eq(s.def.id, &"sapper")
	# Test-only raw source: a visitor just inside the circle at the first poll.
	s.anchor = inc.barn_spot + Vector2(-32, -15)
	s.prev_anchor = s.anchor
	w.squad_grid.move(s)
	for u in s.members:
		u.pos = w.clamp_to_field(s.slot_position(u.slot_index))
		u.prev_pos = u.pos
		w.grid.move(u)
	assert_false(Day.new().begin(p.battle, db, GEN, w))
	var owner := SiegeSession._begin_defense(w, GEN, true)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("Raw armed barn fixture rejected")
		return
	var rec := Recorder.new()
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	var feed := preload("res://src/sim/siege/siege_publication.gd").new()
	assert_true(feed.connect_owner(owner, w))
	for tick in range(1, 251):
		var count := w.squads.size()
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Armed barn mismatch at tick %d" % tick)
			return
		assert_eq(inc.barn_taken, tick >= 5)
		if tick == 5:
			assert_eq(w.squads.size(), count + 1)
			var change := feed.pending()
			assert_false(change.is_empty())
			assert_eq(feed.state().get("barn_taken"), true)
			var lines := 0
			for event: SimEvent in change.get("events", []):
				if event.type == SimEvent.Type.TALK and event.line == SiegeIncidents.BANDIT_LINE:
					lines += 1
					assert_eq(event.plain, event.line)
			assert_eq(lines, int(w.talk != null))
		if tick <= 10:
			assert_eq(w.supplies.found_gold, 1004 if tick >= 5 else 0)


func test_salt_drill_escort_split_and_tent_through_settlement() -> void:
	var db := GameDB.load_default(20)
	var p := _profile(db, "salt_road")
	var expected := _profile(db, "salt_road")
	if p == null or expected == null:
		fail("Could not prepare Salt Road")
		return
	var w := _reference(db, expected)
	assert_eq(w.commander.escalation, 1)
	assert_eq(w.rng_seed, 1337)
	assert_eq(w.siege.incidents.barn_gold, 1069)
	assert_false(w.siege.incidents.barn_bandits)
	var day := Day.new()
	assert_false(day.begin(p.battle, db, GEN, w))
	var admitted := day.begin(p.battle, db, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_false(admitted)
		return
	if not admitted:
		fail("Salt Road needs an owner with drill and escort support")
		return
	var rec := Recorder.new()
	var owner := day.session
	assert_true(rec.capture(w, GEN) == owner.snapshot())
	assert_true(w.commander.captain_kinds.is_empty())
	for tick in range(1, w.siege.assault_end + 1):
		w.step()
		if not owner.step() or rec.capture(w, GEN) != owner.snapshot():
			fail("Salt Road mismatch at tick %d" % tick)
			return
		if tick == 1:
			assert_eq(w.commander.ruses.kind, AssaultRuses.Kind.SPLIT)
			assert_eq(w.get_squad(13).def.id, &"swordsman")
			assert_eq(w.get_squad(14).def.id, &"drill_captain")
			assert_eq(w.get_squad(14).escort_id, 13)
			assert_eq(w.get_squad(21).def.id, &"wight")
		if tick == 3416:
			assert_eq(w.get_squad(6).kills_since, 3262)
			assert_eq(w.get_squad(6).kills_recent, 2)
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_eq(w.tick, 3907)
	assert_true(CampaignBattle.settle(expected.battle, w))
	assert_true(day.settle(p.battle, GEN))
	assert_false(day.settle(p.battle, GEN))
	assert_true(StoryCodec.encode(p) == StoryCodec.encode(expected))
