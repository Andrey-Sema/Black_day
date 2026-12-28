extends TestCase

const Fixture = preload("res://tools/qa/story_operation_assault/fixture.gd")
const Proof = preload("res://src/core/siege_proof.gd")
const SLOT := "manual"
const RUN := "qa_signed_expedition"


func test_paid_authored_expedition_capture_survives_exact_native_resume() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.load_db()
	assert_empty(db.story.errors)
	if not db.story.errors.is_empty():
		return
	var oracle := Fixture.native_oracle(db, true)
	assert_false(oracle.is_empty(), "actual paid native capture")
	if oracle.is_empty():
		return
	assert_eq(oracle["winner"], 1)
	assert_eq(oracle["phase"], CampaignState.Phase.VICTORY)
	assert_true(DataConvert.to_int(oracle["orders"]) > 0)
	var request := Fixture.request()
	var battle := _start(db, request, RUN)
	if battle == null:
		return
	var journal := Fixture.orders(oracle)
	assert_eq(journal.size(), oracle["orders"])
	assert_true(Fixture.play_until(battle, journal, 100))
	var proof := Proof.claim(battle.world())
	assert_true(proof.begins_with(Proof.DOMAIN))
	var pin := battle.suspend()
	assert_false(pin.is_empty())
	if pin.is_empty():
		return
	assert_eq(pin["proof"], proof)
	var author: Dictionary = db.story.nodes[Fixture.ID]
	var resumed := StoryOperationBattle.new()
	author[ExpeditionDirector.AUTHORED_KEY] = "north"
	assert_false(
		resumed.resume(request, db, 2002, RUN, SLOT, pin), "changed author is not an operation"
	)
	var artifact: String = pin["generation"]
	assert_eq(StoryOperationBattle.generation_binding(RUN, SLOT, request, artifact), pin)
	author[ExpeditionDirector.AUTHORED_KEY] = "line"
	if not resumed.resume(request, db, 2002, RUN, SLOT, pin):
		fail("exact assault continuation: " + resumed.problem)
		return
	assert_eq(Proof.claim(resumed.world()), proof)
	assert_true(Fixture.play_until(resumed, journal, DataConvert.to_int(oracle["ticks"])))
	assert_eq(Proof.claim(resumed.world()), oracle["proof"])
	author[ExpeditionDirector.AUTHORED_KEY] = "north"
	assert_true(resumed.take_result() == null, "changed author cannot claim victory")
	author[ExpeditionDirector.AUTHORED_KEY] = "line"
	var result := resumed.take_result()
	_check_result(result, request, RUN, oracle, true)
	assert_true(resumed.take_result() == null)
	assert_eq(StoryOperationBattle.prune_generations(RUN, SLOT, request, ""), OK)


func test_idle_authored_expedition_loses_to_native_timeout_not_loading_failure() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.load_db()
	var oracle := Fixture.native_oracle(db, false)
	assert_false(oracle.is_empty(), "actual idle timeout")
	if oracle.is_empty():
		return
	assert_eq(oracle["winner"], 0)
	assert_eq(oracle["phase"], CampaignState.Phase.DEFEAT)
	var request := Fixture.request()
	var battle := _start(db, request, "qa_lost_expedition")
	if battle == null:
		return
	assert_true(
		Fixture.play_until(battle, Fixture.orders(oracle), DataConvert.to_int(oracle["ticks"]))
	)
	_check_result(battle.take_result(), request, "qa_lost_expedition", oracle, false)


func _start(db: GameDB, request: StoryOperationRequest, run: String) -> StoryOperationBattle:
	var preparation := Fixture.prepare(db)
	var battle := StoryOperationBattle.new()
	if preparation == null or not battle.begin(request, preparation, db, 2001, run, SLOT):
		fail(
			(
				"one authored assault should be admitted: %s; %s"
				% [battle.problem, SiegeRefusal.text()]
			)
		)
		return null
	return battle


func _check_result(
	result: StoryOperationResult,
	request: StoryOperationRequest,
	run: String,
	oracle: Dictionary,
	won: bool
) -> void:
	assert_true(result != null)
	if result == null:
		return
	assert_true(result.matches(run, SLOT, request))
	assert_eq(result.winner, int(won))
	assert_eq(result.player_team(), 1)
	assert_eq(result.succeeded(), won)
	assert_eq(result.ending, "won" if won else "lost")
	assert_eq(result.proof, oracle["proof"])
	assert_eq(result.ticks, oracle["ticks"])
	assert_true(
		result.evidence == null, "do not report the defending team's stores as the attacker's"
	)
	var encoded: Variant = DataConvert.parse_json(JSON.stringify(result.write()))
	var restored := StoryOperationResult.read(encoded)
	assert_true(restored != null and restored.write() == result.write())
	print(
		"ASSAULT_QA_BRIDGE won=",
		won,
		" winner=",
		result.winner,
		" ticks=",
		result.ticks,
		" orders=",
		oracle["orders"]
	)


func test_operation_envelope_is_not_the_authored_mechanics_proposal() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.load_db()
	var state := Fixture.prepare(db)
	if state == null or not CampaignBattle.begin(state, false):
		fail("actual authored expedition preparation")
		return
	var replay := CampaignBattle.scenario(state, db)
	replay.setup[StoryOperationCheckpoint.REQUEST_KEY] = Fixture.request().write()
	# This would previously invalidate an actual authored expedition.
	assert_true(BattleSetup.from_replay(db, replay).siege == null)
	# Only the operation's already authenticated wrapper is isolated. A different
	# unknown field remains covered by the strict realized descriptor.
	replay.setup[StoryOperationCheckpoint.SCOPE_KEY] = {"fixture": true}
	var runner := StoryOperationBattle._open(state, replay, db, 2011)
	assert_true(runner != null)
	replay.setup["foreign_mechanics"] = 7
	assert_true(StoryOperationBattle._open(state, replay, db, 2012) == null)
	assert_true(replay.setup.has(StoryOperationCheckpoint.REQUEST_KEY))
	assert_true(replay.setup.has(StoryOperationCheckpoint.SCOPE_KEY))


func test_assault_cancel_is_signed_at_tick_zero_and_multiday_is_still_out_of_scope() -> void:
	if not NativeBridge.available() or not NativeBridge.enabled:
		return
	var db := Fixture.load_db()
	var request := Fixture.request()
	const RUN_CANCEL := "qa_cancelled_assault"
	var battle := _start(db, request, RUN_CANCEL)
	if battle == null:
		return
	var cancelled := battle.cancel()
	assert_true(cancelled != null and cancelled.matches(RUN_CANCEL, SLOT, request))
	if cancelled != null:
		assert_true(cancelled.proof.begins_with(Proof.DOMAIN))
		assert_true(StoryOperationCancellation.read(cancelled.write()) != null)
	assert_true(battle.take_result() == null)
	var row: Dictionary = db.story.nodes[Fixture.ID]
	row["days"] = 2
	var state := Fixture.prepare(db)
	assert_true(state != null)
	assert_false(StoryOperationBattle.new().begin(request, state, db, 2013, RUN_CANCEL, SLOT))
