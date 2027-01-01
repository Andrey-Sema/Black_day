# gdlint: disable=max-returns
extends TestCase
## Fixed strategic durations, signed unit fixtures, and two real native tactical phases.

const Funded = preload("res://tests/sim/funded_checkpoint_fixture.gd")
const Tx = preload("res://src/core/story_strategic_transactions.gd")
const NativeProof = preload("res://src/core/siege_proof.gd")
const RUN := "qa_multiday"
const SLOT := "manual"
const ARMY := "qa_engaged"
const OTHER := "qa_relief"
const RESERVE := "qa_reserve"
const FIRST := "qa_hold_first"
const SECOND := "qa_hold_second"
const THIRD := "qa_hold_third"
const PROOF := "defense-v22:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const OPEN := 10000
const FIRST_END := 11520
const SECOND_END := 12960
const THIRD_END := 14400
const NATIVE_END := 60 * SimWorld.TICK_RATE


func before_each() -> void:
	_clear_fixture_slot()


func after_each() -> void:
	_clear_fixture_slot()


func _clear_fixture_slot() -> void:
	var path := ProjectSettings.globalize_path(StoryCampaignCheckpoint.slot_path(RUN, SLOT))
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	for phase: Array in [["op_1", FIRST, 7], ["op_2", SECOND, 9], ["op_3", THIRD, 10]]:
		var request := StoryOperationRequest.make(
			str(phase[0]), ARMY, str(phase[1]), "fort", DataConvert.to_int(phase[2])
		)
		StoryOperationBattle.prune_generations(RUN, SLOT, request, "")


static func _map() -> StrategicRoadMap:
	return (
		StrategicRoadMap
		. read(
			{
				"nodes": ["home", "fort", "supply", "depot", "ford"],
				"roads":
				[
					{"a": "home", "b": "fort", "minutes": OPEN},
					{"a": "supply", "b": "depot", "minutes": 300},
					{"a": "ford", "b": "depot", "minutes": 500},
				],
			}
		)
	)


func _planned(map: StrategicRoadMap) -> StrategicTurn:
	var turn := StrategicTurn.start(map, {ARMY: "home", OTHER: "supply", RESERVE: "ford"})
	assert_true(turn.plan(ARMY, PackedStringArray(["home", "fort"]), FIRST))
	assert_true(
		turn.schedule_order("a_supply", OPEN, OTHER, PackedStringArray(["supply", "depot"]))
	)
	assert_true(turn.schedule_order("b_locked", 10040, ARMY, PackedStringArray(["fort", "home"])))
	assert_true(
		turn.schedule_order("c_battle", 10090, RESERVE, PackedStringArray(["ford", "depot"]), THIRD)
	)
	assert_true(
		turn.schedule_order("d_relief", 10310, OTHER, PackedStringArray(["depot", "supply"]))
	)
	assert_true(
		turn.schedule_order("e_at_end", FIRST_END, RESERVE, PackedStringArray(["ford", "depot"]))
	)
	return turn


func _pending(map: StrategicRoadMap) -> StrategicTurn:
	var turn := _planned(map)
	assert_eq(turn.finish_week(), OPEN)
	assert_eq(turn.day(), 7)
	assert_eq(turn.order_receipts().size(), 0)
	return turn


static func _follow() -> Array:
	return [
		{"mission_id": SECOND, "end_minute": SECOND_END},
		{"mission_id": THIRD, "end_minute": THIRD_END},
	]


static func _request(turn: StrategicTurn) -> StoryOperationRequest:
	var row := turn.pending_operation()
	row["version"] = StoryOperationRequest.VERSION
	return StoryOperationRequest.read(row)


## This issuer is for calendar mechanics only. The integration below uses the real owner.
static func _fixture_result(turn: StrategicTurn, ending: String = "held") -> StoryOperationResult:
	var winner := 1 if ending == "lost" else 0
	return StoryOperationResult._issue(RUN, SLOT, _request(turn), winner, ending, 100, PROOF)


func test_crossing_dawns_and_week_preserves_request_and_exact_npc_ordering() -> void:
	var map := _map()
	var step := _pending(map)
	var skip := _pending(map)
	var initial_request := _request(step)
	for turn: StrategicTurn in [step, skip]:
		assert_true(turn.begin_operation_window(FIRST_END, _follow()))
		assert_false(turn.begin_operation_window(SECOND_END))
		assert_eq(turn.advance(1200), 0, "ordinary advance still stops at pending combat")
		assert_eq(turn.continue_week(), 0, "the interrupted old week skip is consumed")
		assert_false(turn.operation_ready())
		assert_false(turn.resolve_operation(_fixture_result(turn), RUN, SLOT))
	assert_eq(step.advance_operation(79), 79)
	assert_eq(step.day(), 7)
	assert_eq(step.advance_operation(1), 1)
	assert_eq(step.day(), 8)
	assert_eq(step.week(), 2)
	var checkpoint := JSON.stringify(step.write())
	step = StrategicTurn.read(map, DataConvert.parse_json(checkpoint))
	if step == null:
		fail("a pending request whose original day already passed must reload")
		return
	assert_eq(JSON.stringify(step.write()), checkpoint)
	assert_true(_request(step).same_as(initial_request))
	assert_eq(step.advance_operation(500), 500)
	assert_eq(step.advance_operation(940), 940)
	assert_eq(skip.advance_operation(9223372036854775807), FIRST_END - OPEN)
	assert_eq(skip.write(), step.write())
	assert_eq(step.day(), 9)
	assert_eq(step.position(ARMY), {"node": "fort"}, "engaged army is held")
	assert_eq(step.position(OTHER), {"node": "supply"}, "uninvolved army makes a return march")
	assert_eq(step.position(RESERVE), {"node": "ford"}, "no second tactical owner or teleport")
	assert_eq(
		step.order_receipts(),
		[
			{"id": "a_supply", "minute": OPEN, "status": "accepted"},
			{"id": "b_locked", "minute": 10040, "status": "rejected"},
			{"id": "c_battle", "minute": 10090, "status": "rejected"},
			{"id": "d_relief", "minute": 10310, "status": "accepted"},
			{"id": "e_at_end", "minute": FIRST_END, "status": "accepted"},
		]
	)
	assert_true(step.operation_ready())
	assert_eq(step.advance_operation(1), 0, "the endpoint cannot earn additional days")


func test_authored_phase_chain_consumes_only_exact_success_and_stops_on_defeat() -> void:
	var map := _map()
	var turn := _pending(map)
	var following := _follow()
	assert_true(turn.begin_operation_window(FIRST_END, following))
	(following[0] as Dictionary)["mission_id"] = "changed"
	var detached := turn.operation_window()
	(detached["following"] as Array).clear()
	assert_eq(turn.operation_window().get("following"), _follow())
	assert_eq(turn.advance_operation(FIRST_END - OPEN), FIRST_END - OPEN)
	var first_receipt := _fixture_result(turn)
	assert_true(turn.resolve_operation(first_receipt, RUN, SLOT))
	assert_eq(turn.last_operation().get("operation_id"), "op_1")
	var next := _request(turn)
	assert_eq(next.operation_id, "op_2")
	assert_eq(next.army_id, ARMY)
	assert_eq(next.mission_id, SECOND)
	assert_eq(next.node_id, "fort")
	assert_eq(next.day, 9)
	assert_eq(turn.operation_window().get("chain_id"), "op_1")
	assert_eq(turn.operation_window().get("phase"), 2)
	assert_false(turn.resolve_operation(first_receipt, RUN, SLOT))
	assert_false(turn.resolve_operation(_fixture_result(turn), RUN, SLOT))
	var encoded := JSON.stringify(turn.write())
	turn = StrategicTurn.read(map, DataConvert.parse_json(encoded))
	if turn == null:
		fail("the second phase must survive reopening")
		return
	assert_eq(JSON.stringify(turn.write()), encoded)
	assert_eq(turn.advance_operation(SECOND_END - FIRST_END), SECOND_END - FIRST_END)
	assert_eq(turn.position(RESERVE), {"node": "depot"}, "same-minute scheduled order takes effect")
	var lost := _fixture_result(turn, "lost")
	assert_true(turn.resolve_operation(lost, RUN, SLOT))
	assert_eq(turn.last_operation().get("operation_id"), "op_2")
	assert_eq(turn.pending_operation(), {})
	assert_eq(turn.operation_window(), {})
	assert_false(turn.resolve_operation(lost, RUN, SLOT))
	assert_eq(turn.advance(1), 1, "ordinary travel reopens without the aborted phase")
	assert_eq(turn.position(ARMY), {"node": "fort"}, "defeat itself is not a teleport")


func test_late_tactical_zero_cancel_does_not_rewind_elapsed_strategic_time() -> void:
	var map := _map()
	var turn := _pending(map)
	assert_true(turn.begin_operation_window(FIRST_END, _follow()))
	var request := _request(turn)
	assert_eq(turn.advance_operation(500), 500)
	var wrong := StoryOperationCancellation._issue("other_run", SLOT, request, PROOF)
	var before := turn.write()
	assert_false(turn.cancel_operation(wrong, RUN, SLOT))
	assert_eq(turn.write(), before)
	var cancellation := StoryOperationCancellation._issue(RUN, SLOT, request, PROOF)
	assert_true(turn.cancel_operation(cancellation, RUN, SLOT))
	assert_eq(turn.pending_operation(), {})
	assert_eq(turn.last_operation().get("day"), 7, "the receipt still binds the original day")
	assert_eq(turn.minute(), OPEN + 500)
	assert_eq(turn.day(), 8)
	assert_eq(turn.last_disposition(), "cancelled")
	assert_false(turn.cancel_operation(cancellation, RUN, SLOT))
	assert_true(StrategicTurn.read(map, turn.write()) != null)


func test_evacuated_result_never_commissions_a_new_phase() -> void:
	var turn := _pending(_map())
	assert_true(turn.begin_operation_window(FIRST_END, _follow()))
	assert_eq(turn.advance_operation(FIRST_END - OPEN), FIRST_END - OPEN)
	var escaped := _fixture_result(turn, "evacuated")
	assert_true(escaped.succeeded(), "the signed evacuation can have player winner")
	assert_true(turn.resolve_operation(escaped, RUN, SLOT))
	assert_eq(turn.operation_window(), {})
	assert_eq(turn.pending_operation(), {})


func test_authoritative_funded_owner_may_stop_chain_without_rewriting_success() -> void:
	var map := _map()
	var turn := _pending(map)
	assert_true(turn.begin_operation_window(FIRST_END, _follow()))
	assert_eq(turn.advance_operation(FIRST_END - OPEN), FIRST_END - OPEN)
	var result := _fixture_result(turn)
	assert_true(result.succeeded())
	assert_false(turn.resolve_operation(result, "other_run", SLOT, false))
	assert_true(turn.resolve_operation(result, RUN, SLOT, false))
	assert_eq(turn.pending_operation(), {})
	assert_eq(turn.operation_window(), {})
	assert_eq(turn.last_disposition(), "result")
	assert_eq(turn.last_operation().get("operation_id"), result.request.operation_id)
	assert_eq(turn.position(ARMY), {"node": "fort"})
	assert_false(turn.resolve_operation(result, RUN, SLOT, false))
	assert_true(StrategicTurn.read(map, turn.write()) != null)


func test_invalid_author_data_and_forged_window_do_not_mutate_or_load() -> void:
	var map := _map()
	var turn := _pending(map)
	var old := turn.write()
	assert_false(turn.begin_operation_window(OPEN))
	assert_false(turn.begin_operation_window(9223372036854775807))
	assert_false(turn.begin_operation_window(OPEN + StrategicOperationWindow.MAX_DURATION + 1))
	assert_false(
		turn.begin_operation_window(OPEN + 1, _follow()), "follow-up must open a later day"
	)
	for bad: Array in [
		[{"mission_id": "broken id", "end_minute": SECOND_END}],
		[{"mission_id": SECOND, "end_minute": FIRST_END}],
		[{"mission_id": SECOND, "end_minute": SECOND_END + 0.5}],
		[{"mission_id": SECOND, "end_minute": SECOND_END, "duration": 1}],
		[null],
	]:
		assert_false(turn.begin_operation_window(FIRST_END, bad))
	assert_eq(turn.write(), old)
	assert_false(old.has("operation_window"), "default one-day wire form is unchanged")
	assert_true(turn.begin_operation_window(FIRST_END, _follow()))
	assert_eq(turn.advance_operation(500), 500)
	var valid := turn.write()
	for replaced: Dictionary in [
		{"operation_id": "op_2"},
		{"chain_id": "op_2"},
		{"start_minute": OPEN + 1},
		{"end_minute": 10001},
		{"phase": 2},
		{"following": [{"mission_id": THIRD, "end_minute": 10}]},
	]:
		var invalid := valid.duplicate(true)
		(invalid["operation_window"] as Dictionary).merge(replaced, true)
		assert_eq(StrategicTurn.read(map, invalid), null, str(replaced))
	var no_window := valid.duplicate(true)
	no_window.erase("operation_window")
	assert_eq(StrategicTurn.read(map, no_window), null, "legacy pending day cannot be forged")
	var past := valid.duplicate(true)
	(past["pending"] as Dictionary)["day"] = 8
	assert_eq(
		StrategicTurn.read(map, past), null, "active window cannot re-date the signed request"
	)
	assert_eq(turn.write(), valid)


func test_real_cpp_two_phase_checkpoint_crosses_calendar_without_reinterpreting_ticks() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := _catalog()
	var map := _map()
	var prepared := _prepare(db, FIRST)
	var roster := StrategicArmyRoster.capture(ARMY, prepared, 1)
	var opening := (
		Funded
		. open(
			_planned(map),
			StoryCampaignState.new(),
			RUN,
			SLOT,
			"fort",
			{ARMY: roster.write()},
			{
				FIRST: Funded.permit(ARMY, "fort", FIRST_END - OPEN, [SECOND, THIRD]),
				SECOND: Funded.permit(ARMY, "fort", SECOND_END - FIRST_END),
				THIRD: Funded.permit(ARMY, "fort", THIRD_END - SECOND_END),
			}
		)
	)
	if not _save(opening):
		return
	var pending := Tx.advance(opening, OPEN)
	if not _save(pending):
		return
	assert_eq(pending.turn.day(), 7)
	assert_eq(pending.turn.order_receipts().size(), 0)
	var request := pending.pending_request()
	var active := Tx.stage_launch(pending, prepared, db, 201)
	if not _save(active):
		return
	var battle := _resume(db, active, 201)
	if battle == null:
		return
	battle.step(24)
	assert_eq(battle.world().cpp_ticks, 24)
	var binding := battle.suspend()
	assert_true(not binding.is_empty())
	var pinned := Tx.checkpoint(active, binding)
	if not _save(pinned):
		return
	_cross_dawn_and_first_result(db, map, request, pinned)


func _cross_dawn_and_first_result(
	db: GameDB,
	map: StrategicRoadMap,
	request: StoryOperationRequest,
	pinned: StoryStrategicSnapshot
) -> void:
	var later := Tx.advance(pinned, 80)
	if not _save(later):
		return
	assert_eq(later.turn.day(), 8)
	var reopened := StoryCampaignCheckpoint.load_strategic_slot(RUN, SLOT, map)
	if reopened == null:
		fail("native generation must stay valid after calendar advances")
		return
	assert_true(reopened.active_request.same_as(request))
	assert_eq(reopened.turn.minute(), 10080)
	assert_eq(reopened.active_tick, 24)
	var battle := _resume(db, reopened, 202)
	if battle == null:
		return
	assert_eq(battle.world().cpp_ticks, 24)
	assert_eq(NativeProof.claim(battle.world()), reopened.active_proof)
	var first := _native_result(battle)
	if first == null:
		return
	assert_eq(first.ending, "held")
	assert_eq(reopened.turn.minute(), 10080, "native ticks never advance the strategic clock")
	assert_true(Tx.settle(reopened, first) == null)
	var before_end := Tx.advance(reopened, 1440)
	assert_true(before_end != null and before_end.turn.minute() == FIRST_END)
	if not _save(before_end):
		return
	var done := Tx.settle(before_end, first)
	if not _save(done):
		return
	reopened = StoryCampaignCheckpoint.load_strategic_slot(RUN, SLOT, map)
	if reopened == null:
		fail("receipt and next pending operation must be one strategic commit")
		return
	assert_eq(reopened.receipt.write(), first.write())
	_complete_native_phase_two(db, map, reopened, first)


func _complete_native_phase_two(
	db: GameDB, map: StrategicRoadMap, reopened: StoryStrategicSnapshot, first: StoryOperationResult
) -> void:
	var next := reopened.pending_request()
	assert_eq(next.operation_id, "op_2")
	assert_eq(next.mission_id, SECOND)
	assert_eq(next.day, 9)
	assert_true(Tx.settle(reopened, first) == null)
	var active := Tx.stage_launch(reopened, _prepare(db, SECOND, first), db, 203)
	if not _save(active):
		return
	var battle := _resume(db, active, 203)
	if battle == null:
		return
	var second := _native_result(battle)
	if second == null:
		return
	assert_eq(second.ending, "lost")
	assert_eq(second.request.day, 9)
	assert_true(Tx.settle(active, second) == null, "a defeat awaits the player's exact quote")
	var defeated := Tx.record_defeat(active, second)
	if not _save(defeated):
		return
	var quote := StoryOperationRetreat.quote(second)
	var retreated := Tx.retreat(defeated, str(quote.get("token", "")))
	if not _save(retreated):
		return
	assert_eq(retreated.turn.minute(), SECOND_END)
	reopened = StoryCampaignCheckpoint.load_strategic_slot(RUN, SLOT, map)
	if reopened == null:
		fail("the last settled phase must be durable")
		return
	assert_eq(reopened.receipt.write(), second.write())
	assert_eq(reopened.turn.minute(), SECOND_END)
	assert_eq(reopened.pending_request(), null, "defeat cancels the third authored phase")
	assert_false(reopened.turn.resolve_operation(second, RUN, SLOT))
	assert_true(Tx.retreat(reopened, str(quote.get("token", ""))) == null)
	assert_eq(reopened.estate.treasury.active_count(), 0)


func _save(snapshot: StoryStrategicSnapshot) -> bool:
	if snapshot == null:
		fail("strategic snapshot invalid")
		return false
	var error := StoryCampaignCheckpoint.save_strategic_slot(RUN, SLOT, snapshot)
	assert_eq(error, OK, "the signed strategic transaction must commit")
	return error == OK


func _prepare(db: GameDB, mission: String, previous: StoryOperationResult = null) -> CampaignState:
	var profile := StoryProfile.new()
	if previous != null and previous.succeeded():
		profile.prologue_done.append(previous.request.mission_id)
	var state := profile.prepare(db, mission)
	if state == null:
		fail("authored fixture not prepared: %s" % mission)
		return null
	assert_eq(state.day, 1, "no silent native campaign day advance")
	return state


func _resume(db: GameDB, snapshot: StoryStrategicSnapshot, generation: int) -> StoryOperationBattle:
	var battle := StoryOperationBattle.new()
	if not battle.resume(
		snapshot.active_request, db, generation, RUN, SLOT, snapshot.active_binding()
	):
		fail("real funded owner must admit this phase: %s" % battle.problem)
		return null
	return battle


func _native_result(battle: StoryOperationBattle) -> StoryOperationResult:
	var world := battle.world()
	while world.tick < NATIVE_END and world.get_winner() == SimWorld.NO_WINNER:
		var before := world.tick
		battle.step(mini(100, NATIVE_END - world.tick))
		if world.tick == before or world.cpp_failed:
			fail("the C++ owner stopped")
			return null
	assert_eq(world.cpp_ticks, NATIVE_END)
	var result := battle.take_result()
	assert_true(result != null and result.proof.begins_with("defense-v22:"))
	return result


func _catalog() -> GameDB:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var entries: Array[Dictionary] = []
	for id: String in [FIRST, SECOND]:
		(
			entries
			. append(
				{
					"id": id,
					"name": "Timed phase fixture",
					"act": 1,
					"castle": 6,
					"at": [0, 1],
					"next": [],
					"party": ["swordsman", "archer"],
					"seed": 76191,
					"difficulty": 0,
					"oaths": 0,
					"budget": 1000,
					"seconds": 120,
					"days": 1,
					"palette": 1,
					"reward": "powder",
					"relic": "",
					"scene": [{"speaker": "captain", "line": "Test fixture."}],
					"calendar":
					[
						{
							"day": 1,
							"clock": 60,
							"goal": "stand" if id == FIRST else "rout",
							"vanguard": 0,
							"crowd": 100,
							"marches": [{"at": 55, "from": "east", "kind": "militia", "men": 4}],
						},
					],
				}
			)
		)
	db.story = StoryCatalog.parse(
		FileAccess.get_file_as_string(StoryCatalog.PATH), db, JSON.stringify({"entries": entries})
	)
	assert_empty(db.story.errors)
	return db
