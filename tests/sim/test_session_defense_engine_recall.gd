extends TestCase
## A signed paid morning, with an actual native catapult and a captain on the outside
## of a real western gateway. No injected units, fast travel or mocked command journal.

const A := SiegeCommand.Action
const Proof = preload("res://tools/act1_defense_replay.gd")
const GEN := 70213
const Orders = preload("res://src/core/siege_live_orders.gd")


func _step(runner: SimRunner, replay: Replay, cmd: SimCommand) -> bool:
	if not runner.queue_command(cmd):
		fail("native declined: " + str(cmd.to_dict()))
		return false
	var before := DataConvert.to_int(runner.live.owner.frame()["commands"])
	replay.record(cmd)
	runner.start(1)
	runner.collect()
	assert_eq(runner.world.cpp_ticks, runner.world.tick)
	assert_eq(DataConvert.to_int(runner.live.owner.frame()["commands"]), before + 1)
	return runner.live.stopped.is_empty()


func _accepts(runner: SimRunner, cmd: SimCommand) -> bool:
	var live := runner.live
	var bits := Orders.encode(runner.world, live.owner, cmd)
	return DataConvert.to_bool(
		live.owner._native.call(&"accepts", GEN, runner.world.tick + 1, bits)
	)


func test_captain_cancels_live_catapult_attack_through_open_west_gate() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var saved := CampaignFort.saved_battle(db, state.fort).fortress
	var place := saved.gate_index - 3
	assert_eq(StoryBot.buy_tower(db, state, place, &"ballista", 0), "")
	var site := WallTowerWorks.platform_site(saved, place)
	for _i in 2:
		assert_eq(CampaignTowerAim.turn(state, db, SiegeCommand.AIM_LEFT, site, Vector2.INF), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("verified campaign morning would not start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("native owner refused this bona fide morning")
		return
	var wall := w.siege.fortress
	var gate := wall.segment(60)
	var x := wall.ring.line_of(gate)
	var home := Vector2(x + 100.25, gate.center())
	var outside := Vector2(x - 98.25, gate.center())
	var ids := PackedInt32Array([10])
	var hero := w.get_squad(10)
	if not _stage(runner, replay, gate, ids, home, outside):
		return
	while w.tick < 600 and hero.anchor.x > outside.x + 5.0:
		runner.start(1)
		runner.collect()
	assert_true(hero.anchor.x < x, "the hero really walked outside")
	var catapult: SiegeMachine
	for machine in w.siege.machines:
		if machine.profile.id == &"catapult" and machine.pos.x < x and machine.active():
			catapult = machine
			break
	if catapult == null:
		fail("the actual western catapult did not appear")
		return
	_recall(runner, replay, gate, hero, catapult, home, outside)
	assert_eq(Proof.verify(state, replay, w, GEN + 1), "")


func _recall(
	runner: SimRunner,
	replay: Replay,
	gate: SiegeSegment,
	hero: SimSquad,
	catapult: SiegeMachine,
	home: Vector2,
	outside: Vector2
) -> void:
	var w := runner.world
	var x := w.siege.fortress.ring.line_of(gate)
	var ids := PackedInt32Array([hero.id])
	var now := w.tick + 1
	assert_eq(catapult.state, SiegeMachine.State.WORK)
	assert_true(_accepts(runner, MoveCommand.create(now, ids, home)), "the return route is legal")
	if not _step(runner, replay, SiegeCommand.create(now, A.ATTACK_ENGINE, catapult.id, ids)):
		return
	if not _reopen(runner, replay, gate, ids, home, outside):
		return
	var recall := MoveCommand.create(w.tick + 1, ids, home)
	if not _step(runner, replay, recall):
		return
	runner.start(115)
	runner.collect()
	assert_true(hero.anchor.x > x + 65, "the acknowledged order actually brought the hero inside")
	assert_eq(w.cpp_ticks, w.tick)
	assert_empty(w.validate())


func _stage(
	runner: SimRunner,
	replay: Replay,
	gate: SiegeSegment,
	ids: PackedInt32Array,
	home: Vector2,
	outside: Vector2
) -> bool:
	if not _step(runner, replay, MoveCommand.create(1, ids, home)):
		return false
	runner.start(19)
	runner.collect()
	if not _step(runner, replay, SiegeCommand.create(21, A.OPEN_GATE, gate.index)):
		return false
	assert_true(gate.passable(), "the actual west gate must be open")
	return _step(runner, replay, MoveCommand.create(22, ids, outside))


func _reopen(
	runner: SimRunner,
	replay: Replay,
	gate: SiegeSegment,
	ids: PackedInt32Array,
	home: Vector2,
	outside: Vector2
) -> bool:
	var now := runner.world.tick + 1
	# Core 71: with real side gates the garrison rides out on any day (FOUR_SIDES.md).
	assert_true(
		_accepts(runner, MoveCommand.create(now, ids, outside + Vector2(-200, 0))),
		"the western field is open to a sally"
	)
	assert_false(
		_accepts(runner, MoveCommand.create(now, ids, Vector2(-5000, outside.y))),
		"but not a place off the field"
	)
	if not _step(runner, replay, SiegeCommand.create(now, A.CLOSE_GATE, gate.index)):
		return false
	assert_false(gate.passable())
	assert_false(
		_accepts(runner, MoveCommand.create(now + 1, ids, home)),
		"an attack does not let the hero cross shut gates"
	)
	if not _step(runner, replay, SiegeCommand.create(now + 1, A.OPEN_GATE, gate.index)):
		return false
	return true


func test_captain_can_target_a_live_ballista_from_its_exterior_front() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := StoryProfile.new().prepare(db, "raven_keep")
	StoryBot.prepare(db, state, true)
	var wall := CampaignFort.saved_battle(db, state.fort).fortress
	assert_eq(StoryBot.buy_tower(db, state, wall.gate_index - 3, &"ballista", 0), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), db)
	if state == null or not state.verified or not CampaignBattle.begin(state, false):
		fail("the signed paid defense did not start")
		return
	var replay := CampaignBattle.scenario(state, db)
	var w := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(w, false)
	if not runner.begin_defense(state, GEN):
		fail("the native owner refused the paid morning")
		return
	_target_ballista(runner, replay)
	assert_eq(Proof.verify(state, replay, w, GEN + 1), "")


func _target_ballista(runner: SimRunner, replay: Replay) -> void:
	var w := runner.world
	var wall := w.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var hero := w.get_squad(10)
	var ids := PackedInt32Array([hero.id])
	var open := SiegeCommand.create(1, A.OPEN_GATE, gate.index)
	var move := MoveCommand.create(2, ids, Vector2(wall.x + 98.25, gate.center()))
	if not _step(runner, replay, open) or not _step(runner, replay, move):
		return
	while w.tick < 1800:
		for engine in w.siege.machines:
			if engine.profile.id != &"ballista" or engine.pos.x <= wall.x or not engine.active():
				continue
			assert_true(hero.anchor.x > wall.x, "the hero had to walk outside first")
			_step(runner, replay, SiegeCommand.create(w.tick + 1, A.ATTACK_ENGINE, engine.id, ids))
			assert_empty(w.validate())
			return
		runner.start(20)
		runner.collect()
	fail("the scenario never produced a real eastern ballista")
