extends TestCase
## Synthetic map and travel costs only; this test does not turn on a second campaign.

const RUN := "qa_run"
const SLOT := "qa_slot"
const PROOF := "defense-v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

const CAPTAIN := "qa_scout_army"
const OTHER := "qa_relief_army"
const MISSION := "qa_written_defense"
const CAMP := "qa_camp"
const FORD := "qa_ford"
const PASS := "qa_pass"
const HAMLET := "qa_hamlet"
const REFUGE := "qa_refuge"


static func _map_data(camp_to_ford: int = 5040) -> Dictionary:
	return {
		"nodes": [CAMP, FORD, PASS, HAMLET, REFUGE],
		"roads":
		[
			{"a": CAMP, "b": FORD, "minutes": camp_to_ford},
			{"a": FORD, "b": PASS, "minutes": 8640},
			{"a": HAMLET, "b": REFUGE, "minutes": 6000},
		],
	}


static func _start(map: StrategicRoadMap) -> StrategicTurn:
	return StrategicTurn.start(map, {CAPTAIN: CAMP, OTHER: HAMLET})


## Graph-only unit fixture: sign the expected request through the test-only issuer.
## This is not evidence of a native victory; real adapter tests prove terminal provenance.
static func _fixture_request(turn: StrategicTurn, id: String = "") -> StoryOperationRequest:
	var data := turn.pending_operation()
	if data.is_empty():
		data = turn.last_operation()
	if data.is_empty():
		return null
	if not id.is_empty():
		data["operation_id"] = id
	data["version"] = StoryOperationRequest.VERSION
	return StoryOperationRequest.read(data)


static func _accept_fixture(turn: StrategicTurn, id: String) -> bool:
	var receipt := StoryOperationResult._issue(
		RUN, SLOT, _fixture_request(turn, id), 0, "held", 100, PROOF
	)
	return turn.resolve_operation(receipt, RUN, SLOT)


func test_live_calendar_and_week_fast_forward_use_the_same_travel_time() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var live := _start(map)
	var skipped := _start(map)
	for turn: StrategicTurn in [live, skipped]:
		assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD, PASS])))
		assert_true(turn.plan(OTHER, PackedStringArray([HAMLET, REFUGE])))
		assert_eq(turn.position(CAPTAIN), {"node": CAMP}, "an order is not a teleport")
		assert_false(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD])))
	assert_eq(skipped.finish_week(), 10080)
	for minutes: int in [1, 1439, 3600, 5040]:
		assert_eq(live.advance(minutes), minutes)
	assert_eq(skipped.write(), live.write(), "skip and live frames have the same state")
	assert_eq(
		skipped.position(CAPTAIN), {"from": FORD, "to": PASS, "elapsed": 5040, "duration": 8640}
	)
	assert_eq(skipped.position(OTHER), {"node": REFUGE})
	assert_eq(skipped.day(), 8)
	assert_eq(skipped.week(), 2)
	assert_eq(skipped.advance(3600), 3600)
	assert_eq(skipped.position(CAPTAIN), {"node": PASS}, "the unfinished march carries forward")
	assert_eq(skipped.minute(), 13680)


func test_operation_pauses_every_army_and_resumes_the_same_week_after_reload() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_false(turn.plan(OTHER, PackedStringArray([HAMLET, REFUGE]), MISSION))
	assert_true(turn.plan(OTHER, PackedStringArray([HAMLET, REFUGE])))
	assert_eq(turn.finish_week(), 5040)
	assert_eq(turn.day(), 4)
	assert_eq(turn.minute(), 5040)
	assert_eq(
		turn.pending_operation(),
		{
			"operation_id": "op_1",
			"army_id": CAPTAIN,
			"mission_id": MISSION,
			"node_id": FORD,
			"day": 4
		}
	)
	assert_eq(turn.position(CAPTAIN), {"node": FORD})
	assert_eq(
		turn.position(OTHER), {"from": HAMLET, "to": REFUGE, "elapsed": 5040, "duration": 6000}
	)
	assert_eq(turn.advance(10080), 0)
	assert_eq(turn.finish_week(), 0)
	assert_eq(turn.continue_week(), 0)
	assert_false(turn.plan(CAPTAIN, PackedStringArray([FORD, CAMP])))
	var checkpoint := JSON.stringify(turn.write())
	var restored := StrategicTurn.read(map, DataConvert.parse_json(checkpoint))
	if restored == null:
		fail("An interrupted week must reopen from its exact snapshot")
		return
	assert_eq(JSON.stringify(restored.write()), checkpoint)
	assert_false(_accept_fixture(restored, "op_2"))
	assert_eq(JSON.stringify(restored.write()), checkpoint)
	assert_true(_accept_fixture(restored, "op_1"))
	assert_eq(restored.last_operation(), turn.pending_operation())
	assert_false(_accept_fixture(restored, "op_1"))
	assert_eq(restored.continue_week(), 5040)
	assert_eq(restored.minute(), 10080)
	assert_eq(restored.continue_week(), 0, "continuation must not add another week")
	assert_eq(restored.position(OTHER), {"node": REFUGE})
	assert_true(restored.plan(CAPTAIN, PackedStringArray([FORD, CAMP]), MISSION))
	assert_eq(restored.advance(5040), 5040)
	var again := StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(restored.write())))
	if again == null:
		fail("A later operation and the last released lock must both persist")
		return
	assert_eq(again.pending_operation().get("operation_id"), "op_2")
	assert_eq(again.last_operation().get("operation_id"), "op_1")
	assert_false(_accept_fixture(again, "op_1"))
	assert_true(_accept_fixture(again, "op_2"))
	assert_false(_accept_fixture(again, "op_2"))


func test_arrival_at_week_boundary_does_not_autoplay_the_next_week() -> void:
	var map := StrategicRoadMap.read(_map_data(10080))
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_eq(turn.finish_week(), 10080)
	assert_eq(turn.day(), 8)
	assert_eq(turn.week(), 2)
	assert_eq(turn.pending_operation().get("day"), 8)
	assert_true(_accept_fixture(turn, "op_1"))
	assert_eq(turn.continue_week(), 0)
	assert_eq(turn.minute(), 10080)


func test_rejects_nonphysical_routes_and_the_wrong_map() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var turn := _start(map)
	var before := turn.write()
	for path: Array in [
		[],
		[CAMP],
		[FORD, CAMP],
		[CAMP, REFUGE],
		[CAMP, FORD, CAMP],
		[CAMP, FORD, "unknown"],
	]:
		assert_false(turn.plan(CAPTAIN, PackedStringArray(path)), str(path))
	assert_false(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), "not a valid id"))
	assert_false(turn.plan("unknown", PackedStringArray([CAMP, FORD])))
	assert_eq(turn.write(), before, "rejected orders never write any partial state")
	assert_eq(StrategicTurn.read(StrategicRoadMap.read(_map_data(5041)), before), null)
	var definition := _map_data()
	var nodes: Array = definition["nodes"]
	nodes.reverse()
	var roads: Array = definition["roads"]
	roads.reverse()
	for row: Dictionary in roads:
		var a: String = row["a"]
		row["a"] = row["b"]
		row["b"] = a
	var equivalent := StrategicRoadMap.read(definition)
	assert_eq(equivalent.identity(), map.identity())
	assert_true(StrategicTurn.read(equivalent, before) != null)


func test_compiler_and_checkpoint_reject_malformed_data() -> void:
	for road: Variant in [
		{"a": FORD, "b": CAMP, "minutes": 5},  # duplicate in reverse direction
		{"a": CAMP, "b": CAMP, "minutes": 5},
		{"a": CAMP, "b": "unknown", "minutes": 5},
		{"a": CAMP, "b": PASS, "minutes": 5.5},
		{"a": CAMP, "b": PASS, "minutes": 0},
		{"a": CAMP, "b": PASS, "minutes": true},
		{"a": CAMP, "b": PASS, "minutes": 525601},
		null,
	]:
		var raw := _map_data()
		var roads: Array = raw["roads"]
		roads.append(road)
		assert_eq(StrategicRoadMap.read(raw), null, str(road))
	var duplicate := _map_data()
	var nodes: Array = duplicate["nodes"]
	nodes.append(CAMP)
	assert_eq(StrategicRoadMap.read(duplicate), null)
	var map := StrategicRoadMap.read(_map_data())
	var turn := _start(map)
	assert_true(turn.plan(OTHER, PackedStringArray([HAMLET, REFUGE])))
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_eq(turn.finish_week(), 5040)
	var expected := turn.write()
	for replacements: Dictionary in [
		{"minute": 10.5},
		{"week_target": 10081},
		{"operation_seq": 0},
		{"last": expected["pending"]},
		{"pending": {}},
		{"last_disposition": "result"},
		{"intent": {"army_id": OTHER, "mission_id": MISSION}},
	]:
		var malformed := expected.duplicate(true)
		malformed.merge(replacements, true)
		assert_eq(StrategicTurn.read(map, malformed), null, str(replacements))
	for fields: Dictionary in [
		{"node_id": CAMP},
		{"day": 5},
		{"operation_id": "op_2"},
		{"army_id": OTHER},
	]:
		var malformed := expected.duplicate(true)
		var pending: Dictionary = malformed["pending"]
		pending.merge(fields, true)
		assert_eq(StrategicTurn.read(map, malformed), null, str(fields))
	var changed := expected.duplicate(true)
	var armies: Dictionary = changed["armies"]
	var other: Dictionary = armies[OTHER]
	other["elapsed"] = 6000
	assert_eq(StrategicTurn.read(map, changed), null)
	assert_eq(turn.write(), expected)


func test_an_interrupted_fast_forward_needs_the_operation_that_caused_it() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_eq(turn.advance(100), 100)
	var partial := turn.write()
	partial["week_target"] = 10080
	assert_eq(
		StrategicTurn.read(map, partial), null, "an ordinary partial march is not a paused skip"
	)
	assert_eq(turn.finish_week(), 4940)
	assert_true(_accept_fixture(turn, "op_1"))
	var checkpoint := JSON.stringify(turn.write())
	var restored := StrategicTurn.read(map, DataConvert.parse_json(checkpoint))
	if restored == null:
		fail("A settled operation may leave the week cursor paused before continuation")
		return
	assert_eq(JSON.stringify(restored.write()), checkpoint)
	assert_eq(restored.continue_week(), 5040)
	assert_eq(restored.minute(), 10080)


func test_calendar_caps_the_amount_before_adding_it() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var raw := _start(map).write()
	raw["minute"] = StrategicTurn.MAX_MINUTE - 1
	var turn := StrategicTurn.read(map, raw)
	if turn == null:
		fail("The last supported minute is a valid strategic snapshot")
		return
	assert_eq(turn.advance(9223372036854775807), 1)
	assert_eq(turn.minute(), StrategicTurn.MAX_MINUTE)
	assert_eq(turn.advance(1), 0)
	assert_eq(turn.finish_week(), 0)
	assert_eq(turn.continue_week(), 0)


func _queue_fixture(map: StrategicRoadMap, reverse_insertion: bool = false) -> StrategicTurn:
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	var ids: Array[String] = ["npc_first", "npc_same_minute"]
	if reverse_insertion:
		ids.reverse()
	for id: String in ids:
		assert_true(turn.schedule_order(id, 1000, OTHER, PackedStringArray([HAMLET, REFUGE])))
	assert_true(
		turn.schedule_order("npc_during_arrival", 5040, OTHER, PackedStringArray([HAMLET, REFUGE]))
	)
	assert_true(
		turn.schedule_order("npc_turn_back", 7000, OTHER, PackedStringArray([REFUGE, HAMLET]))
	)
	assert_false(turn.schedule_order("npc_first", 9000, OTHER, PackedStringArray([REFUGE, HAMLET])))
	return turn


func test_npc_queue_survives_manual_operation_and_matches_live_clock() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var paused := _queue_fixture(map, true)
	assert_eq(paused.finish_week(), 5040)
	assert_eq(
		paused.order_receipts(),
		[
			{"id": "npc_first", "minute": 1000, "status": "accepted"},
			{"id": "npc_same_minute", "minute": 1000, "status": "rejected"},
		]
	)
	assert_eq(
		paused.position(OTHER), {"from": HAMLET, "to": REFUGE, "elapsed": 4040, "duration": 6000}
	)
	var restored := StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(paused.write())))
	if restored == null:
		fail("NPC queue and its cursor must survive the interrupted week")
		return
	assert_false(_accept_fixture(restored, "op_2"))
	assert_eq(restored.order_receipts(), paused.order_receipts())
	assert_true(_accept_fixture(restored, "op_1"))
	assert_eq(restored.minute(), 5040, "the deferred same-minute dispatch costs no time")
	assert_eq(restored.order_receipts().size(), 3)
	assert_false(_accept_fixture(restored, "op_1"))
	assert_eq(restored.order_receipts().size(), 3)
	restored = StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(restored.write())))
	if restored == null:
		fail("A confirmed operation must keep the exact NPC cursor")
		return
	assert_eq(restored.continue_week(), 5040)
	assert_eq(restored.continue_week(), 0)
	assert_eq(restored.order_receipts().size(), 4)
	assert_eq(
		restored.order_receipts()[-1], {"id": "npc_turn_back", "minute": 7000, "status": "accepted"}
	)
	assert_eq(
		restored.position(OTHER), {"from": REFUGE, "to": HAMLET, "elapsed": 3080, "duration": 6000}
	)
	var live := _queue_fixture(map)
	for slice: int in [999, 17, 4024]:
		assert_eq(live.advance(slice), slice)
	assert_eq(live.pending_operation(), paused.pending_operation())
	assert_true(_accept_fixture(live, "op_1"))
	for slice: int in [1959, 1, 3080]:
		assert_eq(live.advance(slice), slice)
	assert_eq(live.write(), restored.write())


func test_due_npc_order_after_boundary_operation_does_not_skip_a_week() -> void:
	var map := StrategicRoadMap.read(_map_data(10080))
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_true(
		turn.schedule_order("npc_boundary", 10080, OTHER, PackedStringArray([HAMLET, REFUGE]))
	)
	assert_eq(turn.finish_week(), 10080)
	assert_eq(turn.order_receipts().size(), 0)
	assert_true(_accept_fixture(turn, "op_1"))
	assert_eq(
		turn.order_receipts(), [{"id": "npc_boundary", "minute": 10080, "status": "accepted"}]
	)
	assert_eq(turn.continue_week(), 0)
	assert_eq(turn.minute(), 10080)
	assert_eq(turn.position(OTHER), {"node": HAMLET})
	assert_eq(turn.advance(1), 1)
	assert_eq(turn.position(OTHER), {"from": HAMLET, "to": REFUGE, "elapsed": 1, "duration": 6000})


func test_npc_order_validation_and_checkpoint_cursor() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var turn := _start(map)
	assert_false(turn.schedule_order("bad", 0, OTHER, PackedStringArray([HAMLET, REFUGE])))
	assert_false(turn.schedule_order("bad", 1, "missing", PackedStringArray([HAMLET, REFUGE])))
	assert_false(turn.schedule_order("bad", 1, OTHER, PackedStringArray([HAMLET, CAMP])))
	assert_false(turn.schedule_order("bad id", 1, OTHER, PackedStringArray([HAMLET, REFUGE])))
	var queued := _queue_fixture(map)
	assert_eq(queued.finish_week(), 5040)
	var snapshot := queued.write()
	for replacement: Dictionary in [{"next_order": 0}, {"next_order": 3}, {"next_order": 100}]:
		var wrong := snapshot.duplicate(true)
		wrong.merge(replacement, true)
		assert_eq(StrategicTurn.read(map, wrong), null, str(replacement))
	var copy := snapshot.duplicate(true)
	var orders: Array = copy["orders"]
	var future: Dictionary = orders[-1]
	future["status"] = "accepted"
	assert_eq(StrategicTurn.read(map, copy), null)
	copy = snapshot.duplicate(true)
	orders = copy["orders"]
	orders.reverse()
	assert_eq(StrategicTurn.read(map, copy), null)
	copy = snapshot.duplicate(true)
	orders = copy["orders"]
	orders.append((orders[-1] as Dictionary).duplicate(true))
	assert_eq(StrategicTurn.read(map, copy), null)
	assert_eq(queued.write(), snapshot, "a failed read does not mutate the active turn")


func test_second_manual_operation_in_same_week_keeps_the_queue_cursor() -> void:
	var definition := _map_data()
	var roads: Array = definition["roads"]
	(roads[2] as Dictionary)["minutes"] = 1000
	var map := StrategicRoadMap.read(definition)
	var turn := _start(map)
	assert_true(turn.plan(CAPTAIN, PackedStringArray([CAMP, FORD]), MISSION))
	assert_true(
		turn.schedule_order("npc_battle", 5040, OTHER, PackedStringArray([HAMLET, REFUGE]), MISSION)
	)
	assert_eq(turn.finish_week(), 5040)
	assert_true(_accept_fixture(turn, "op_1"))
	turn = StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(turn.write())))
	if turn == null:
		fail("A resumed interval may have a newly queued operation")
		return
	assert_eq(turn.continue_week(), 1000)
	assert_eq(turn.pending_operation().get("operation_id"), "op_2")
	assert_eq(turn.pending_operation().get("army_id"), OTHER)
	assert_eq(turn.last_operation().get("operation_id"), "op_1")
	assert_false(_accept_fixture(turn, "op_1"))
	assert_true(_accept_fixture(turn, "op_2"))
	assert_eq(turn.continue_week(), 4040)
	assert_eq(turn.minute(), 10080)
	assert_eq(turn.order_receipts().size(), 1)


func test_only_same_run_slot_signed_result_can_release_the_map_lock() -> void:
	var turn := _queue_fixture(StrategicRoadMap.read(_map_data()))
	assert_eq(turn.finish_week(), 5040)
	var pending := turn.write()
	var request := _fixture_request(turn)
	var result := StoryOperationResult._issue(RUN, SLOT, request, 0, "held", 100, PROOF)
	var foreign := StoryOperationResult._issue("other_run", SLOT, request, 0, "held", 100, PROOF)
	var wrong_slot := StoryOperationResult._issue(RUN, "other_slot", request, 0, "held", 100, PROOF)
	assert_false(turn.resolve_operation(foreign, RUN, SLOT))
	assert_false(turn.resolve_operation(wrong_slot, RUN, SLOT))
	assert_false(turn.resolve_operation(null, RUN, SLOT))
	var tampered := StoryOperationResult.read(result.write())
	tampered.ticks += 1
	assert_false(turn.resolve_operation(tampered, RUN, SLOT))
	assert_eq(turn.write(), pending, "all unbound or changed receipts leave the map untouched")
	assert_true(turn.resolve_operation(result, RUN, SLOT))
	assert_eq(turn.last_disposition(), "result")
	assert_false(turn.resolve_operation(result, RUN, SLOT))
	assert_eq(turn.order_receipts().size(), 3)


func test_cancellation_resumes_same_minute_without_a_result_or_reusing_id() -> void:
	var map := StrategicRoadMap.read(_map_data())
	var turn := _queue_fixture(map)
	assert_eq(turn.finish_week(), 5040)
	var request := _fixture_request(turn)
	var cancellation := StoryOperationCancellation._issue(RUN, SLOT, request, PROOF)
	var encoded := cancellation.write()
	assert_eq(encoded.get("ticks"), 0)
	assert_false(encoded.has("winner"))
	assert_false(encoded.has("evidence"))
	var foreign := StoryOperationCancellation._issue("other_run", SLOT, request, PROOF)
	var wrong_slot := StoryOperationCancellation._issue(RUN, "other_slot", request, PROOF)
	var before := turn.write()
	assert_false(turn.cancel_operation(foreign, RUN, SLOT))
	assert_false(turn.cancel_operation(wrong_slot, RUN, SLOT))
	assert_eq(turn.write(), before)
	assert_true(turn.cancel_operation(cancellation, RUN, SLOT))
	assert_eq(turn.minute(), 5040)
	assert_eq(turn.last_disposition(), "cancelled")
	assert_eq(turn.order_receipts().size(), 3)
	assert_false(turn.cancel_operation(cancellation, RUN, SLOT))
	var snapshot := turn.write()
	var restored := StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(snapshot)))
	if restored == null:
		fail("Cancellation has its own persisted disposition")
		return
	assert_eq(restored.last_operation(), turn.last_operation())
	assert_eq(restored.last_disposition(), "cancelled")
	assert_false(restored.cancel_operation(cancellation, RUN, SLOT))
	var malformed := snapshot.duplicate(true)
	malformed["last_disposition"] = ""
	assert_eq(StrategicTurn.read(map, malformed), null)
	assert_eq(restored.continue_week(), 5040)
	assert_eq(restored.minute(), 10080)
	assert_eq(restored.order_receipts().size(), 4)
	assert_true(restored.plan(CAPTAIN, PackedStringArray([FORD, CAMP]), MISSION))
	assert_eq(restored.advance(5040), 5040)
	assert_eq(restored.pending_operation().get("operation_id"), "op_2")
	assert_eq(restored.last_disposition(), "cancelled")
	assert_false(restored.cancel_operation(cancellation, RUN, SLOT))
	assert_true(_accept_fixture(restored, "op_2"))
	assert_eq(restored.last_disposition(), "result")
