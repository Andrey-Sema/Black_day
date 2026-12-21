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
	assert_eq(n, 5)
