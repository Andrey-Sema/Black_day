extends TestCase


# The longest legal IDs/routes are intentionally test-only; this is not the world map.
func _wire_fixture(armies: int, road_minutes: int) -> Dictionary:
	var nodes := PackedStringArray()
	var roads: Array = []
	for i in 1024:
		var id := "node_" + ("%023d" % i)
		nodes.append(id)
		if i > 0:
			roads.append({"a": nodes[i - 1], "b": id, "minutes": road_minutes})
	var starts := {}
	for i in armies:
		starts["army_%023d" % i] = nodes[0]
	return {
		"map": StrategicRoadMap.read({"nodes": Array(nodes), "roads": roads}),
		"route": nodes,
		"starts": starts
	}


func test_route_wire_budget_rejects_before_mutating_and_recovers_after_arrival() -> void:
	var fixture := _wire_fixture(112, 1)
	var map: StrategicRoadMap = fixture["map"]
	var route: PackedStringArray = fixture["route"]
	var turn := StrategicTurn.start(map, fixture["starts"] as Dictionary)
	assert_true(turn != null)
	for i in 30:
		assert_true(turn.plan("army_%023d" % i, route))
	var previous := turn.write()
	var wire := JSON.stringify(previous)
	_check_wire_bound(turn, "30 full routes across 112 armies")
	assert_false(turn.plan("army_%023d" % 30, route, "blocked_mission"))
	assert_eq(
		JSON.stringify(turn.write()).sha256_text(),
		wire.sha256_text(),
		"oversized route changes no state"
	)
	var oversized := previous.duplicate(true)
	oversized["armies"]["army_%023d" % 30]["route"] = Array(route.slice(1))
	assert_true(StrategicTurn.read(map, oversized) == null, "oversized restore must fail")
	var restored := StrategicTurn.read(map, DataConvert.parse_json(wire))
	assert_true(restored != null, "all accepted legal routes must remain readable")
	assert_eq(turn.advance(1023), 1023)
	assert_true(turn.plan("army_%023d" % 30, route), "traversed suffix frees wire capacity")


func test_pending_npc_orders_reserve_their_dispatch_route_and_never_fail_from_quota() -> void:
	var fixture := _wire_fixture(2, 525600)
	var map: StrategicRoadMap = fixture["map"]
	var route: PackedStringArray = fixture["route"]
	var turn := StrategicTurn.start(map, fixture["starts"] as Dictionary)
	var other := "army_%023d" % 1
	var first := "army_%023d" % 0
	for i in 15:
		assert_true(turn.schedule_order("npc_%024d" % i, i + 1, first, route))
	assert_true(turn.plan(other, route))
	_check_wire_bound(turn, "15 reserved NPC routes plus independent march")
	var before := turn.write()
	var wire := JSON.stringify(before)
	assert_false(turn.schedule_order("npc_over", 16, first, route))
	assert_eq(JSON.stringify(turn.write()).sha256_text(), wire.sha256_text())
	var oversized := before.duplicate(true)
	var extra: Dictionary = ((oversized["orders"] as Array)[-1] as Dictionary).duplicate(true)
	extra["id"] = "npc_over"
	extra["minute"] = 16
	(oversized["orders"] as Array).append(extra)
	assert_true(StrategicTurn.read(map, oversized) == null, "queued duplicate reserve must fit")
	var restored := StrategicTurn.read(map, DataConvert.parse_json(wire))
	if restored == null:
		fail("Accepted pending orders must survive checkpoint")
		return
	assert_eq(restored.advance(1), 1)
	_check_wire_bound(restored, "NPC order dispatched from reserved route")
	assert_eq(
		restored.order_receipts(), [{"id": "npc_%024d" % 0, "minute": 1, "status": "accepted"}]
	)
	assert_eq(restored.advance(14), 14)
	assert_eq(restored.order_receipts().size(), 15)
	assert_eq(restored.order_receipts()[-1]["status"], "rejected", "busy route, not quota")
	assert_true(StrategicTurn.read(map, restored.write()) != null)


func _check_wire_bound(turn: StrategicTurn, label: String) -> void:
	var actual := JSON.stringify(turn.write()).to_utf8_buffer().size()
	var bound := turn.wire_bytes_bound()
	assert_true(actual <= bound, label + ": canonical JSON exceeds bound")
	assert_true(bound <= StrategicTurn.MAX_WIRE_BYTES, label + ": exceeds signed budget")
	print("WIRE ", label, ": actual=", actual, " bound=", bound)


func test_wire_bound_covers_max_identifiers_clock_and_both_operation_metadata_rows() -> void:
	var fixture := _wire_fixture(1024, 1)
	var map: StrategicRoadMap = fixture["map"]
	var turn := StrategicTurn.start(map, fixture["starts"] as Dictionary)
	var raw := turn.write()
	var army := "army_%023d" % 0
	var mission := "miss_%023d" % 0
	var node := "node_%023d" % 0
	# A well-formed decoder-bound clock with the largest supported decimal fields.
	var now := StrategicTurn.MAX_MINUTE - 1
	raw["minute"] = now
	raw["operation_seq"] = now
	var day := now / StrategicTurn.DAY_MINUTES + 1
	raw["pending"] = {
		"operation_id": "op_%d" % now,
		"army_id": army,
		"mission_id": mission,
		"node_id": node,
		"day": day
	}
	raw["last"] = {
		"operation_id": "op_%d" % (now - 1),
		"army_id": army,
		"mission_id": mission,
		"node_id": node,
		"day": day
	}
	raw["last_disposition"] = "cancelled"
	raw["orders"] = [
		{
			"id": "npc_%024d" % 0,
			"minute": now + 1,
			"army_id": army,
			"route": Array((fixture["route"] as PackedStringArray).slice(0, 2)),
			"mission_id": mission,
			"status": "pending"
		}
	]
	turn = StrategicTurn.read(map, DataConvert.parse_json(JSON.stringify(raw)))
	if turn == null:
		fail("Largest scalar metadata and all 1024 idle armies must fit the envelope")
		return
	_check_wire_bound(turn, "1024 armies plus max clock and both operation metadata rows")
	assert_eq(turn.write(), raw)
