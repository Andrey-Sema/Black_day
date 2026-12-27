extends TestCase
## A castle of rank 2 on the C++ owner (siege_session_castle.gd, battle_castle.cpp). The owner
## runs CastleSiegeEvents; the live world rebuilds its squads and mirrors its record. Rolls
## are made certain through the rules, so each test sees its event within a few seconds.
const DefenseBot = preload("res://tools/act1_defense_bot.gd")
const Player = preload("res://tools/act1_play.gd")
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const LINDEN := "res://tests/sim/fixtures/linden_gate_d4_morning.json"
const TICKS: int = 1500


## The vassal's two riders ride to the well and the corrupt official's gold is found.
func test_rank_two_castle_rolls_its_cavalry_and_gold() -> void:
	var run := _run(false)
	if run.is_empty():
		return
	var w: SimWorld = run.world
	var e := w.siege.castle_events
	assert_eq(e.record.gold_day, e.day, "the official is exposed today")
	assert_true(e.corruption_gold > 0, "with a reward")
	assert_eq(e.record.cavalry_day, e.day, "the vassal answers today")
	assert_eq(e.cavalry_ids.size(), CastleSiegeEvents.CAVALRY_COUNT, "both riders reach the well")
	for id in e.cavalry_ids:
		var s := w.get_squad(id)
		assert_true(s != null and s.team == 0 and s.def.id == &"dragoon", "a rider squad")


## A record that already counts three breaches sends Ferdinand's Guard at once.
func test_rank_two_castle_sends_the_guard() -> void:
	var run := _run(true)
	if run.is_empty():
		return
	var w: SimWorld = run.world
	var e := w.siege.castle_events
	assert_true(e.record.guard_used, "the guard is spent for the day")
	assert_eq(e._guard_next, 0, "both guard squads landed")
	assert_eq(_count(w, &"greatsword"), 1, "the greatswords joined")


## The receipt carries the day's record: rebuilt as the campaign's settlement does it
## (SiegeSessionDay), CastleSiegeEvents.settle pays the official's gold and enlists both riders.
func test_rank_two_castle_receipt_pays_gold_and_riders() -> void:
	var run := _run(false)
	if run.is_empty():
		return
	var w: SimWorld = run.world
	var state: CampaignState = run.state
	var runner: SimRunner = run.runner
	var replay: Replay = run.replay
	var player := Player.new(w.db)
	var limit := w.siege.assault_end + Player.SLACK_TICKS
	var result := player._run(
		runner, limit, null, DefenseBot.new(replay), DefenseBot.CampaignDay.new(replay)
	)
	assert_true(result.is_empty(), result)
	var day := runner.live.transaction
	var r: Dictionary = day.session._native.call(&"receipt", day.session._generation, w.tick)
	assert_true(r.has("castle"), "the receipt carries the castle's record")
	var settled := BattleSetup.from_replay(w.db, replay)
	if not day._army(settled, r) or not Day._castle(settled, r):
		fail("the receipt rebuilds the castle's squads and record")
		return
	var e := settled.siege.castle_events
	assert_eq(e.cavalry_ids, w.siege.castle_events.cavalry_ids, "the same riders")
	for id in e.cavalry_ids:
		var rider := settled.get_squad(id)  # null once the battle killed it
		assert_true(rider == null or rider.def.id == &"dragoon", "a rider squad")
	var riders := _dragoons(state)
	var paid := e.settle(state, settled)
	assert_true(paid > 0 and paid == e.corruption_gold, "the official's gold is paid")
	assert_eq(_dragoons(state), riders + CastleSiegeEvents.CAVALRY_COUNT, "both riders enlist")
	assert_eq(state.castle_event_record.cavalry_day, e.day)
	assert_eq(state.castle_event_record.gold_day, e.day)


func _run(guard: bool) -> Dictionary:
	if not NativeBridge.enabled or not NativeBridge.available():
		return {}
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	db.rules.events.vassal_chance = 10000
	db.rules.events.corruption_chance = 10000
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(LINDEN), db, false, true)
	if state == null:
		fail("the fixture loads")
		return {}
	state.buildings["castle"] = 2
	if guard:
		state.castle_event_record.breaches = PackedInt32Array([200, 201, 202])
	DefenseBot.CampaignDay.prepare(db, state)
	if not CampaignBattle.begin(state, false):
		fail("the campaign begins the battle")
		return {}
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	assert_eq(w.siege.keep.level, 2)
	assert_true(w.siege.castle_events != null, "the castle's events run today")
	if guard:
		assert_eq(_count(w, &"greatsword"), 0, "no greatswords before the guard")
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits it: %s" % SimRoute.refusal(w, true))
		return {}
	for i in TICKS / 30:
		runner.start(30)
		runner.collect()
		if not runner.live.stopped.is_empty() or w.siege.winner != SimWorld.NO_WINNER:
			break
	assert_true(runner.live.stopped.is_empty(), "the owner runs: %s" % runner.live.stopped)
	assert_empty(w.validate())
	return {"world": w, "state": state, "runner": runner, "replay": replay}


static func _dragoons(state: CampaignState) -> int:
	var n := 0
	for row in state.roster:
		if str(row.get("kind")) == "dragoon":
			n += 1
	return n


static func _count(w: SimWorld, kind: StringName) -> int:
	var n := 0
	for s in w.squads:
		if s.team == 0 and s.def.id == kind:
			n += 1
	return n
