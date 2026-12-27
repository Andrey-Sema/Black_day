# gdlint: disable=max-returns
extends TestCase
## The written prologue's evacuation may succeed even after the keep falls.
## Survivors in the immutable result are not necessarily all live arena actors.
const SIEGE := "union_siege"
const ARCHER := 6
const GEN := 20391
const PATH := "user://evacuation-receipt-save.json"
const Lean = preload("res://tests/sim/lean_enemy.gd")
const DefenseDay = preload("res://src/sim/siege/siege_session_defense_day.gd")


func test_partial_evacuation_with_wall_garrison_settles_after_signed_restore() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	if state == null:
		return
	var retry := CampaignCodec.encode(state)
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var runner := _begin(db, state, replay, GEN)
	if runner == null:
		return
	var w := runner.world
	var garrison := int(w.supplies.deployment[ARCHER])
	var guard := w.get_squad(garrison)
	assert_true(guard != null and guard.shares_wall_slots, "archers have shared wall seats")
	if guard == null or not guard.shares_wall_slots:
		return
	var member := guard.members[0].id
	var seat := CampaignDeployment.seats_of(_row(state, ARCHER))[0]
	_run(runner, 60)
	# Evacuate by the west road. The remaining archer company is deliberately
	# posted at the wall while everyone else follows the written order.
	for _i in 120:
		if w.siege.scripted.away >= w.siege.scripted.needed():
			break
		_retreat(runner, replay, garrison)
		_run(runner, 40)
	assert_true(w.siege.scripted.away >= w.siege.scripted.needed())
	assert_true(w.siege.scripted.away < w.siege.scripted.people)
	assert_eq(runner.live.winner, SimWorld.NO_WINNER)
	if runner.live.winner != SimWorld.NO_WINNER:
		return
	var original := CampaignCodec.encode(state)
	# Write a genuine same-build signed checkpoint while the evacuation is
	# underway. Continue at exactly the saved position with the same orders.
	assert_eq(BattleSave.write(w, replay, 0, original, retry, PATH), OK)
	var save := BattleSave.read(PATH)
	BattleSave.remove(PATH)
	assert_true(save != null)
	if save == null:
		return
	var restored := CampaignCodec.decode(save.campaign, db, true)
	assert_true(restored != null, CampaignCodec.trouble)
	if restored == null:
		return
	var copy := _begin(db, restored, save.replay, GEN + 1)
	if copy == null:
		return
	assert_true(
		copy.live.restore(
			copy.world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		),
		"same signed checkpoint and accepted journal"
	)
	_open_east(runner)
	_open_east(copy)
	_run(runner, 4800)
	_run(copy, 4800)
	var receipt := _terminal(runner, GEN)
	var again := _terminal(copy, GEN + 1)
	assert_eq(receipt.get("winner"), 0)
	assert_eq(w.siege.scripted.outcome, ScriptedBattle.Outcome.AWAY)
	assert_eq(receipt.get("keep_hp"), 0, "actual enemy column took the keep")
	if receipt.is_empty() or again.is_empty():
		return
	assert_eq(receipt.troops[(member - 1) * 4 + 2], 0, "left-behind archer is lost")
	# The terminal receipt must not claim a seat for any of its dead actors.
	var posts: PackedInt64Array = receipt.shared_post_seats
	var troops: PackedInt64Array = receipt.troops
	for i in range(0, posts.size(), 2):
		assert_true(troops[(posts[i] - 1) * 4 + 2] > 0, "seat of a dead actor")
	# Keep the validation strict: deliberately inserting a dead actor's former
	# seat must still be refused by the reconstruction boundary.
	var malformed := receipt.duplicate(true)
	malformed["shared_post_seats"] = PackedInt64Array([member, seat])
	var private := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(runner.live.transaction._army(private, malformed))
	assert_false(DefenseDay._shared_posts(private, malformed))
	assert_eq(CampaignCodec.encode(state), original)
	# The same real result, even resumed from disk, is settled exactly once.
	again.generation = GEN
	assert_eq(receipt, again, "terminal owner receipt after Continue")
	var settled_original := runner.live.settle(state, w)
	var settled_restored := copy.live.settle(restored, copy.world)
	assert_true(settled_original, "original settlement")
	assert_true(settled_restored, "restored settlement")
	if not settled_original or not settled_restored:
		assert_eq(CampaignCodec.encode(state), original, "failed settlement consumed nothing")
		return
	assert_eq(state.scene_end, "evacuated")
	assert_true(_row(state, ARCHER).is_empty(), "no survivors in the abandoned company")
	assert_eq(CampaignCodec.encode(state), CampaignCodec.encode(restored))
	var settled := CampaignCodec.encode(state)
	assert_false(runner.live.settle(state, w), "a receipt cannot be consumed twice")
	assert_eq(CampaignCodec.encode(state), settled)
	assert_empty(state.audit())
	_completed_profile(state, db)


func _completed_profile(state: CampaignState, db: GameDB) -> void:
	# CampaignFlow advances a last-day story settlement straight to victory,
	# then StoryFlow persists the profile. That very checkpoint must reopen.
	assert_eq(state.fort.get("keep_hp"), 0)
	assert_true(state.advance())
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	profile.battle = state
	assert_true(profile.record_victory(db))
	assert_eq(profile.prologue_end, "evacuated")
	var decoded := StoryCodec.decode(StoryCodec.encode(profile), db)
	assert_true(decoded != null, CampaignCodec.trouble)
	if decoded != null:
		assert_eq(decoded.prologue_end, "evacuated")
		assert_eq(
			DataConvert.to_int(decoded.battle.fort.get("keep_hp")),
			0,
			"do not pretend the keep survived"
		)
		assert_true(decoded.available(db.story, db.story.start))
	# Even a correctly signed checkpoint with the wrong ending is not legal.
	profile.prologue_end = "held"
	assert_true(StoryCodec.decode(StoryCodec.encode(profile), db) == null)
	profile.prologue_end = "evacuated"
	var next := profile.prepare(db, db.story.start)
	assert_true(next != null, "next story scene opens")
	if next == null:
		return
	next.day = next.duration
	next.phase = CampaignState.Phase.VICTORY
	next.fort["keep_hp"] = 0
	assert_true(profile.record_victory(db))
	assert_true(StoryCodec.decode(StoryCodec.encode(profile), db) == null, "ordinary victory")


func test_destroyed_keep_cannot_be_loaded_into_a_playable_battle() -> void:
	var db := Lean.old_numbers(GameDB.load_default(SimWorld.TICK_RATE))
	var state := _morning(db)
	if state == null:
		return
	state.fort["keep_hp"] = 0
	# Even the explicit mission permission cannot make a morning or an
	# assault playable on the destroyed keep of an unfinished scene.
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, false, true, SIEGE) == null)
	assert_true(CampaignBattle.begin(state, false))
	assert_true(CampaignCodec.decode(CampaignCodec.encode(state), db, true, true, SIEGE) == null)
	var replay := CampaignBattle.scenario(state, db)
	assert_false(CampaignCodec.valid_battle(replay.setup["campaign"] as Dictionary, db))


func _morning(db: GameDB) -> CampaignState:
	# A short author-written last day; the first day has already damaged the
	# keep, carried in a legal checkpoint. No trial commands or mocked battle
	# verdict: the east column itself takes the keep once the gates are opened.
	var calendar: Array = (db.story.nodes[SIEGE]["calendar"] as Array).duplicate()
	calendar[-1] = {
		"day": 8,
		"vanguard": 100,
		"crowd": 100,
		"clock": 240,
		"exit_at": 2,
		"share": 25,
		"grace": 10,
		"residents": 2,
		"marches": [{"at": 70, "from": "east", "kind": "greatsword", "men": 80}]
	}
	db.story.nodes[SIEGE]["calendar"] = calendar
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	var state := profile.prepare(db, SIEGE)
	while state.day < 8:
		SceneCalendar.rest(state)
		state.advance()
	state.fort["keep_hp"] = 1
	assert_eq(_row(state, ARCHER).get("kind"), "archer")
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var empty: Dictionary[int, int] = {}
	for part: SiegeSegment in wall.ring.rear_sections():
		if RangedWallSlots.plan(wall, part.index, 8, empty, false).size() != 8:
			continue
		assert_eq(CampaignDeployment.post(state, db, [ARCHER], wall.center(part), part.index), "")
		var checkpoint := CampaignCodec.decode(CampaignCodec.encode(state), db)
		assert_true(checkpoint != null, CampaignCodec.trouble)
		return checkpoint
	fail("no west wall with the archer company's seats")
	return null


func _row(state: CampaignState, id: int) -> Dictionary:
	for row in state.roster:
		if DataConvert.to_int(row["id"]) == id:
			return row
	return {}


func _begin(db: GameDB, state: CampaignState, replay: Replay, generation: int) -> SimRunner:
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	var ready := runner.begin_defense(state, generation)
	assert_true(ready, SimRoute.refusal(world, true))
	return runner if ready else null


func _retreat(runner: SimRunner, replay: Replay, garrison: int) -> void:
	var w := runner.world
	var fort := w.siege.fortress
	for gate in fort.all_gates:
		var west := fort.center(gate).x < w.siege.keep.point.x
		if west and gate.gate and gate.hp > 0 and not gate.leaves_open:
			_record(
				runner,
				replay,
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)
	var ids := PackedInt32Array()
	for squad in w.squads:
		if squad.id != garrison and squad.team == 0 and squad.is_alive() and not squad.routed:
			ids.append(squad.id)
	if not ids.is_empty():
		_record(runner, replay, MoveCommand.create(w.tick + 1, ids, w.siege.scripted.exit_point))


func _record(runner: SimRunner, replay: Replay, cmd: SimCommand) -> void:
	if runner.queue_command(cmd):
		replay.record(cmd)


func _open_east(runner: SimRunner) -> void:
	var w := runner.world
	var wall := w.siege.fortress
	for gate in wall.all_gates:
		if wall.center(gate).x > w.siege.keep.point.x:
			runner.queue_command(
				SiegeCommand.create(w.tick + 1, SiegeCommand.Action.OPEN_GATE, gate.index)
			)


func _run(runner: SimRunner, ticks: int) -> void:
	for _i in ceili(ticks / 20.0):
		if runner.live.winner != SimWorld.NO_WINNER or not runner.live.stopped.is_empty():
			break
		runner.start(20)
		runner.collect()
	assert_eq(runner.live.stopped, "")


func _terminal(runner: SimRunner, generation: int) -> Dictionary:
	return runner.live.owner._native.call(&"receipt", generation, runner.world.tick)
