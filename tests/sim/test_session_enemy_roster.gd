extends TestCase
## No edits to a generated world: start at CampaignBattle.begin, submit a
## real opening command bundle and compare through the winning tick.
const Story = preload("res://tests/sim/test_story_assault.gd")
const Orders = preload("res://tests/sim/test_session_campaign.gd")
const Riders = preload("res://tests/sim/test_session_riders.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const C = SiegeSession.Command
const GEN := 716


func test_imperial_polearms_counter_a_real_charge() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var unit := Riders.new()
	var rows := [
		[&"imperial_guard", 0, Vector2(1440, 290), 1], [&"gendarme", 1, Vector2(1680, 290), 1]
	]
	var result := unit._case(rows, {1: [C.ATTACK, 2, 1, 0]}, 85)
	assert_empty(unit.failures)
	assert_true((result.watch as int) > 0)
	assert_true((result.brace as int) > 0)
	assert_eq(result.charge as int, 0)


func _check(mission: String, guard_braces: bool) -> void:
	var fixture := Story.new()
	var db := GameDB.load_default(20)
	fixture.db = db
	var state := fixture._state(mission)
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	assert_true(w.front == null)
	var rec := Recorder.new()
	var owner := SiegeSession.start_expedition(w, GEN)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("mission refused: " + mission)
		return
	var commands := Orders.new()
	var opening := commands._orders(w)
	assert_empty(commands.failures)
	assert_true(owner.snapshot() == rec.capture(w, GEN))
	var formed := false
	var cursed := false
	var count := 0
	for t in range(1, w.siege.assault_end + 1):
		if not owner.step(opening if t == 1 else PackedInt64Array()):
			fail("refused %s at tick %d" % [mission, t])
			return
		w.step()
		count += w.events.size()
		if rec.capture(w, GEN) != owner.snapshot():
			fail("diverged %s at tick %d" % [mission, t])
			return
		if mission == "winter_road" and not cursed:
			for u in w.units:
				if u.team == 1 and u.cursed_until > w.tick:
					cursed = true
					break
		if guard_braces and not formed:
			for s in w.squads:
				if s.def.id == &"imperial_guard" and s.mode == SimSquad.Mode.BRACE:
					formed = true
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(not guard_braces or formed)
	assert_true(mission != "winter_road" or cursed)
	assert_true(w.get_winner() != SimWorld.NO_WINNER)
	var result: Dictionary = owner._native.call(&"receipt", GEN, w.tick)
	assert_eq(result.winner, w.get_winner())
	assert_eq(result.events, count)
	assert_false(owner.step())


func test_guard_braces_during_real_assault() -> void:
	_check("iron_toll", true)


func test_reiter_sortie_uses_mounted_damage_against_engines() -> void:
	_check("watch_of_brine", false)


func test_sappers_and_tunnelers_stay_grounded_in_story_mode() -> void:
	_check("sable_ford", false)


func test_undead_roster_survives_full_day_with_curses() -> void:
	_check("winter_road", false)


func test_sortie_scans_past_guard_radius_on_rally() -> void:
	# t831: the surviving scout rider reacquires a squad ~467 px away.
	_check("silver_march", false)


func test_all_authored_assaults_accept_the_first_real_order() -> void:
	var fixture := Story.new()
	var db := GameDB.load_default(20)
	fixture.db = db
	var n := 0
	for id: String in db.story.order:
		if not db.story.is_assault(id):
			continue
		n += 1
		var state := fixture._state(id)
		assert_true(CampaignBattle.begin(state, false))
		var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
		assert_true(w.front == null)
		w.native = null
		w.grid.target_mirror = null
		w.soldier_batch = null
		var owner := SiegeSession.start_expedition(w, GEN)
		if not NativeBridge.enabled or not NativeBridge.available():
			assert_true(owner == null)
			continue
		if owner == null:
			fail("rejected " + id)
			return
		var rec := Recorder.new()
		assert_true(owner.snapshot() == rec.capture(w, GEN), id)
		var commands := Orders.new()
		assert_true(owner.step(commands._orders(w)), id)
		assert_empty(commands.failures)
		w.step()
		assert_true(owner.snapshot() == rec.capture(w, GEN), id)
	assert_eq(n, 28)
