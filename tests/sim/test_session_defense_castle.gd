extends TestCase
## The castle's first upgrade on the C++ owner (NativeSiegeSession::keep_defense): Raven Keep's
## third morning with the keep at 109 HP. The act 1 bot buys the upgrade (keep_hp_rank_1);
## the battle used to be refused at tick 0 for any keep level.
const Assist = preload("res://tools/act1_bot_assist.gd")
const FIXTURE := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const BATTLEMENT := 82.0


func test_castle_rank_one_runs_with_battlement_shots_and_a_gate_guard() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db, false, true)
	if state == null:
		fail("Raven Keep's third morning must load")
		return
	assert_eq(Assist._assist_keep(db, state, {"granted": 0}), 1, "the bot buys the castle")
	assert_true(CampaignBattle.begin(state, false))
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(w.siege.keep.level, 1)
	assert_true(w.siege.keep.defense != null, "rank 1 brings KeepDefense")
	assert_eq(w.siege.keep.hp, 109 + roundi(db.siege.number("keep_hp_rank_1")))
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, 1):
		fail("the owner admits a rank 1 keep: %s" % SimRoute.refusal(w, true))
		return
	var guard := _guard(w)
	assert_true(guard != null, "the gate guard is on the field")
	var shots := 0
	while w.tick < 1200 and (w.tick < 480 or shots == 0) and runner.live.stopped.is_empty():
		runner.start(1)
		runner.collect()
		for p in w.projectiles.active:
			if p.launch_tick == w.tick and _battlement(w, p.origin):
				shots += 1
	assert_true(runner.live.stopped.is_empty(), "the owner keeps running: %s" % runner.live.stopped)
	assert_eq(w.cpp_ticks, w.tick, "every tick on C++")
	assert_true(shots > 0, "the battlements loosed arrows")
	guard = _guard(w)
	assert_true(
		guard != null and guard.stance == SimSquad.Stance.DEFENSIVE, "the guard keeps its duty"
	)
	assert_empty(w.validate())


static func _guard(w: SimWorld) -> SimSquad:
	for squad in w.squads:
		if squad.autonomous_guard and squad.is_alive():
			return squad
	return null


static func _battlement(w: SimWorld, origin: Vector2) -> bool:
	var keep := w.siege.keep.point
	for side: float in [-1.0, 1.0]:
		if origin.distance_to(keep + Vector2(side * BATTLEMENT, 0.0)) < 1.0:
			return true
	return false
