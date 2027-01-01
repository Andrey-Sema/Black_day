extends TestCase
## Tiny authored travel graph. Costs and armies are fixtures, not campaign balance.


func _road_map(crossing: int = 9) -> StrategicRoadMap:
	return (
		StrategicRoadMap
		. read(
			{
				"nodes": ["start", "ford", "hill", "camp", "mill"],
				"roads":
				[
					{"a": "start", "b": "ford", "minutes": crossing},
					{"a": "ford", "b": "hill", "minutes": 3},
					{"a": "start", "b": "camp", "minutes": 2},
					{"a": "ford", "b": "mill", "minutes": 5},
					{"a": "camp", "b": "mill", "minutes": 7},
				],
			}
		)
	)


func _turn(map: StrategicRoadMap, enemy_home: String = "ford") -> StrategicTurn:
	var turn := StrategicTurn.start(map, {"player": "start", "union": enemy_home})
	assert_true(turn.configure_encounters("player", PackedStringArray(["union"])))
	return turn


func _saved(turn: StrategicTurn) -> StrategicTurn:
	return StrategicTurn.read(turn.road_map(), DataConvert.parse_json(JSON.stringify(turn.write())))


func _plan(turn: StrategicTurn, army: String, route: Array, mission: String = "") -> void:
	assert_true(turn.plan(army, PackedStringArray(route), mission), "plan " + army)


func test_odd_edge_crossing_cannot_tunnel_and_keeps_point_on_reversal() -> void:
	var turn := _turn(_road_map())
	_plan(turn, "player", ["start", "ford", "hill"], "qa_fort")
	_plan(turn, "union", ["ford", "start", "camp"])
	assert_eq(turn.advance(2), 2)
	assert_true(turn.pending_encounter().is_empty())
	assert_eq(turn.advance(40), 3)
	assert_eq(
		turn.pending_encounter(),
		{
			"enemy": "union",
			"minute": 5,
			"at_half": 9,
			"node": "",
			"from": "start",
			"to": "ford",
		}
	)
	var restored := _saved(turn)
	assert_true(restored != null, "half-minute encounter reload")
	if restored == null:
		return
	assert_eq(restored.write(), turn.write())
	assert_eq(restored.advance(900), 0, "unresolved encounter halts time")
	assert_eq(restored.encounter_withdrawals(PackedStringArray()), PackedStringArray(["start"]))
	assert_false(restored.resolve_encounter("union", 9, "battle", "qa_fort"))
	assert_false(restored.resolve_encounter("union", 8, "withdraw"))
	assert_eq(restored.write(), turn.write(), "refusals do not move the column")
	assert_true(restored.resolve_encounter("union", 9, "withdraw"))
	assert_eq(
		restored.position("player"),
		{
			"from": "ford",
			"to": "start",
			"elapsed": 4,
			"duration": 9,
		}
	)
	assert_true((restored.write()["intent"] as Dictionary).is_empty())
	assert_false(restored.resolve_encounter("union", 9, "withdraw"), "not twice")
	assert_eq(restored.advance(8), 8)
	assert_eq(restored.position("player"), {"node": "start"})
	assert_true(restored.pending_encounter().is_empty())


func test_one_minute_road_still_detects_crossing_not_two_teleports() -> void:
	var turn := _turn(_road_map(1))
	_plan(turn, "player", ["start", "ford"])
	_plan(turn, "union", ["ford", "start"])
	assert_eq(turn.advance(3), 1)
	assert_eq(turn.pending_encounter().get("at_half"), 1)
	assert_eq(turn.pending_encounter().get("from"), "start")
	assert_eq(turn.pending_encounter().get("to"), "ford")
	assert_true(_saved(turn) != null)
	# Committed minute rounded up to arrival; the old endpoint is now occupied.
	assert_true(turn.encounter_withdrawals(PackedStringArray(["start"])).is_empty())
	assert_false(turn.resolve_encounter("union", 1, "withdraw"))
	assert_true(turn.resolve_encounter("union", 1, "bypass"))
	assert_eq(turn.advance(3), 3)


func test_simultaneous_arrival_at_node_lexical_tie_and_existing_encounter_replay() -> void:
	var map := _road_map(8)
	var turn := (
		StrategicTurn
		. start(
			map,
			{
				"player": "start",
				"z_union": "hill",
				"a_union": "mill",
			}
		)
	)
	assert_true(turn.configure_encounters("player", PackedStringArray(["z_union", "a_union"])))
	assert_true(
		turn.schedule_order("hill_depart", 5, "z_union", PackedStringArray(["hill", "ford"]))
	)
	assert_true(
		turn.schedule_order("mill_depart", 3, "a_union", PackedStringArray(["mill", "ford"]))
	)
	_plan(turn, "player", ["start", "ford", "mill"])
	var before := turn.write()
	var forecast := turn.pursuit(60)
	assert_eq(forecast.get("enemy"), "a_union")
	assert_eq(forecast.get("node"), "ford")
	assert_eq(forecast.get("minute"), 8)
	assert_eq(turn.write(), before, "forecast changes nothing")
	assert_eq(turn.finish_week(), 8)
	assert_eq(turn.pending_encounter(), forecast)
	assert_true(turn.resolve_encounter("a_union", 16, "bypass"))
	assert_eq(turn.advance(30), 0, "distinct enemy in the same place")
	assert_eq(turn.pending_encounter().get("enemy"), "z_union")
	assert_true(turn.resolve_encounter("z_union", 16, "bypass"))
	assert_eq(turn.advance(30), 30, "two acknowledged contacts do not loop")
	assert_eq(turn.position("player"), {"node": "mill"})
	assert_true(turn.pending_encounter().is_empty())


func test_stationary_initial_contact_persists_and_only_rearms_after_separation() -> void:
	var turn := _turn(_road_map(), "start")
	assert_eq(turn.advance(40), 0)
	assert_eq(turn.pending_encounter().get("node"), "start")
	assert_eq(turn.pending_encounter().get("at_half"), 0)
	var restored := _saved(turn)
	assert_true(restored != null)
	if restored == null:
		return
	assert_true(restored.resolve_encounter("union", 0, "bypass"))
	restored = _saved(restored)
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(restored.advance(50), 50, "persisted suppression while stationary")
	_plan(restored, "player", ["start", "camp"])
	assert_eq(restored.advance(2), 2)
	_plan(restored, "player", ["camp", "start"])
	assert_eq(restored.advance(2), 2)
	assert_eq(restored.pending_encounter().get("at_half"), 108)
	assert_eq(restored.pending_encounter().get("node"), "start")
	assert_false(restored.resolve_encounter("union", 0, "bypass"), "stale choice")


func test_no_false_contact_when_paths_share_a_road_at_different_times() -> void:
	var turn := _turn(_road_map(), "start")
	assert_eq(turn.advance(1), 0)
	assert_true(turn.resolve_encounter("union", 0, "bypass"))
	_plan(turn, "union", ["start", "ford", "hill"])
	assert_eq(turn.advance(5), 5)
	_plan(turn, "player", ["start", "ford", "hill"])
	assert_eq(turn.advance(9), 9)
	assert_true(turn.pending_encounter().is_empty(), "two routes on one road do not imply contact")
	assert_eq(turn.advance(3), 3)
	assert_eq(turn.pending_encounter().get("node"), "hill")
	assert_eq(turn.pending_encounter().get("at_half"), 34)


func test_authored_operation_wins_same_minute_and_no_new_tactical_ghost() -> void:
	var turn := _turn(_road_map())
	_plan(turn, "player", ["start", "ford"], "qa_fort")
	assert_eq(turn.advance(90), 9)
	assert_true(turn.pending_encounter().is_empty())
	assert_eq(turn.pending_operation().get("mission_id"), "qa_fort")
	assert_eq(turn.pending_operation().get("node_id"), "ford")
	assert_true(_saved(turn) != null)


func test_encounter_may_request_normal_operation_only_at_node() -> void:
	var turn := _turn(_road_map())
	_plan(turn, "player", ["start", "ford", "hill"])
	assert_eq(turn.advance(90), 9)
	assert_eq(turn.pending_encounter().get("node"), "ford")
	assert_true(turn.is_marching("player"), "contact happened at an intermediate waypoint")
	assert_true(turn.resolve_encounter("union", 18, "battle", "qa_fort"))
	assert_false(turn.is_marching("player"))
	assert_true(turn.pending_encounter().is_empty())
	assert_eq(turn.pending_operation().get("mission_id"), "qa_fort")
	assert_eq(turn.pending_operation().get("node_id"), "ford")
	assert_true(_saved(turn) != null)


func test_node_withdrawal_is_connected_unoccupied_and_clears_intent() -> void:
	var map := _road_map()
	var turn := (
		StrategicTurn
		. start(
			map,
			{
				"player": "start",
				"union": "ford",
				"enemy_mill": "mill",
			}
		)
	)
	assert_true(turn.configure_encounters("player", PackedStringArray(["union", "enemy_mill"])))
	_plan(turn, "player", ["start", "ford", "hill"], "qa_fort")
	assert_eq(turn.advance(90), 9)
	var choices := turn.encounter_withdrawals(PackedStringArray(["camp", "hill", "mill", "start"]))
	assert_eq(choices, PackedStringArray(["hill", "start"]))
	var before := turn.write()
	assert_false(turn.resolve_encounter("union", 18, "withdraw", "camp"))
	assert_false(turn.resolve_encounter("union", 18, "withdraw", "mill"))
	assert_eq(turn.write(), before)
	assert_true(turn.resolve_encounter("union", 18, "withdraw", "start"))
	assert_true((turn.write()["intent"] as Dictionary).is_empty())
	assert_eq(turn.position("player"), {"node": "ford"})
	assert_eq(turn.advance(9), 9)
	assert_eq(turn.position("player"), {"node": "start"})


func test_queued_order_starts_after_due_minute_and_contact_bound_is_exact() -> void:
	var map := _road_map(11)
	var turn := _turn(map)
	_plan(turn, "player", ["start", "ford"])
	assert_true(turn.schedule_order("pursue", 4, "union", PackedStringArray(["ford", "start"])))
	var whole := _saved(turn)
	assert_true(whole != null)
	if whole == null:
		return
	assert_true(whole.pursuit(7).is_empty(), "exact crossing time 7.5 is beyond 7")
	assert_eq(whole.pursuit(8).get("at_half"), 15)
	assert_eq(whole.advance(50), 8)
	for step: int in [1, 3, 2, 1, 1]:
		assert_eq(turn.advance(step), step)
	assert_eq(turn.write(), whole.write(), "chunking different departures yields the same wire")
	assert_eq(turn.order_receipts()[0]["status"], "accepted")


func test_save_decoder_rejects_tampered_contact_geometry_and_clock() -> void:
	var turn := _turn(_road_map())
	_plan(turn, "player", ["start", "ford"])
	_plan(turn, "union", ["ford", "start"])
	assert_eq(turn.advance(30), 5)
	var invalid := turn.write()
	invalid["encounters"]["pending"]["at_half"] = 8
	assert_true(StrategicTurn.read(turn.road_map(), invalid) == null)
	invalid = turn.write()
	invalid["encounters"]["pending"]["to"] = "mill"
	assert_true(StrategicTurn.read(turn.road_map(), invalid) == null)
	invalid = turn.write()
	invalid["encounters"]["suppressed"] = ["union"]
	assert_true(StrategicTurn.read(turn.road_map(), invalid) == null)


func test_acknowledged_pair_separates_then_rearms_inside_one_large_step() -> void:
	var turn := _turn(_road_map(4), "start")
	assert_eq(turn.advance(1), 0)
	assert_true(turn.resolve_encounter("union", 0, "bypass"))
	_plan(turn, "player", ["start", "camp", "mill"])
	_plan(turn, "union", ["start", "ford", "mill"])
	assert_eq(turn.advance(100), 9)
	assert_eq(turn.pending_encounter().get("at_half"), 18)
	assert_eq(turn.pending_encounter().get("node"), "mill")
	assert_true(_saved(turn) != null)


func test_hundred_calendar_chunkings_match_exact_contact_and_persisted_orders() -> void:
	for index: int in 100:
		var road := 3 + index % 18
		var delay := 1 + index % (road - 1)
		var map := _road_map(road)
		var whole := _turn(map)
		_plan(whole, "player", ["start", "ford", "hill"])
		assert_true(
			whole.schedule_order("pursue", delay, "union", PackedStringArray(["ford", "start"]))
		)
		var chopped := _saved(whole)
		assert_true(chopped != null, "case %d starts from exact wire" % index)
		if chopped == null:
			continue
		var at := road + delay
		var elapsed := (at + 1) / 2
		assert_eq(whole.advance(road + delay + 20), elapsed, "case %d" % index)
		for frame: int in elapsed:
			assert_eq(chopped.advance(1), 1, "case %d minute %d" % [index, frame])
		assert_eq(whole.pending_encounter().get("at_half"), at, "case %d" % index)
		assert_eq(chopped.write(), whole.write(), "case %d" % index)
		var round_trip := _saved(chopped)
		assert_true(round_trip != null, "case %d round trip" % index)
		if round_trip != null:
			assert_eq(round_trip.write(), whole.write(), "case %d restored" % index)


func _soak_case(index: int, random: RandomNumberGenerator) -> StrategicTurn:
	var road := random.randi_range(4, 21)
	var map := _road_map(road)
	match index % 3:
		0:
			var turn := _turn(map, "start")
			_plan(turn, "player", ["start", "camp", "mill"])
			_plan(turn, "union", ["start", "ford", "mill"])
			return turn
		1:
			var turn := _turn(map)
			var destination := "hill" if random.randi_range(0, 1) == 0 else "mill"
			_plan(turn, "player", ["start", "ford", destination])
			var route := PackedStringArray(["ford", "start", "camp"])
			assert_true(
				turn.schedule_order("chase", random.randi_range(1, road - 1), "union", route)
			)
			return turn
	var turn := _turn(map, "hill")
	_plan(turn, "player", ["start", "ford", "mill"])
	assert_true(
		turn.schedule_order("hill_patrol", road - 3, "union", PackedStringArray(["hill", "ford"]))
	)
	return turn


func _verify_same_place(before: Dictionary, after: Dictionary, note: String) -> void:
	if before == after:
		return
	assert_eq(before.get("from"), after.get("to"), note + " reverse from")
	assert_eq(before.get("to"), after.get("from"), note + " reverse to")
	assert_eq(before.get("duration"), after.get("duration"), note + " same road")
	assert_eq(
		DataConvert.to_int(before.get("elapsed")) + DataConvert.to_int(after.get("elapsed")),
		DataConvert.to_int(before.get("duration")),
		note + " no teleport"
	)


func _soak_resolution(
	turn: StrategicTurn, random: RandomNumberGenerator, seen: Dictionary, note: String
) -> bool:
	var offer := turn.pending_encounter()
	var enemy := str(offer["enemy"])
	var at := DataConvert.to_int(offer["at_half"])
	var key := "%s:%d" % [enemy, at]
	if seen.has(key):
		fail(note + " repeated contact " + key)
		return false
	seen[key] = true
	var locked := turn.write()
	assert_eq(turn.advance(12), 0, note + " locked")
	assert_eq(turn.write(), locked, note + " locked unchanged")
	var reopened := _saved(turn)
	if reopened == null:
		fail(note + " contact did not reopen")
		return false
	var exits := turn.encounter_withdrawals(
		PackedStringArray(["camp", "ford", "hill", "mill", "start"])
	)
	var withdraw := not exits.is_empty() and random.randi_range(0, 1) == 0
	var choice := "withdraw" if withdraw else "bypass"
	var target := exits[0] if withdraw and not str(offer["node"]).is_empty() else ""
	var previous := turn.position("player")
	if (
		not turn.resolve_encounter(enemy, at, choice, target)
		or not reopened.resolve_encounter(enemy, at, choice, target)
	):
		fail(note + " legal choice refused")
		return false
	assert_eq(turn.write(), reopened.write(), note + " exact choice after reopen")
	_verify_same_place(previous, turn.position("player"), note)
	assert_false(turn.resolve_encounter(enemy, at, choice, target), note + " duplicate refusal")
	return true


func test_hundred_seeds_cover_contacts_withdrawal_bypass_and_calendar_progress() -> void:
	for index: int in 100:
		var random := RandomNumberGenerator.new()
		random.seed = 20270101 + index
		var turn := _soak_case(index, random)
		var seen := {}
		var note := "seed %d" % random.seed
		for iteration: int in 80:
			if turn.minute() >= 60:
				break
			if not turn.pending_encounter().is_empty():
				if not _soak_resolution(turn, random, seen, note):
					break
				continue
			var copy := _saved(turn)
			if copy == null:
				fail(note + " idle state did not reopen")
				break
			var budget := mini(60 - turn.minute(), random.randi_range(1, 13))
			turn.advance(budget)
			for minute: int in budget:
				if not copy.pending_encounter().is_empty():
					break
				copy.advance(1)
			assert_eq(turn.write(), copy.write(), note + " whole vs small steps")
		assert_eq(turn.minute(), 60, note + " no calendar deadlock")
		assert_true(not seen.is_empty(), note + " contact exercised")


func _pursuit_turn(delay: int) -> StrategicTurn:
	var turn := StrategicTurn.start(_road_map(), {"player": "start", "union": "start"})
	assert_true(turn.configure_encounters("player", PackedStringArray(["union"]), delay))
	return turn


func _witness_bypass(turn: StrategicTurn) -> void:
	assert_eq(turn.advance(3), 0)
	assert_eq(turn.pending_encounter().get("node"), "start")
	assert_true(turn.resolve_encounter("union", 0, "bypass"))
	_plan(turn, "player", ["start", "ford", "hill"])


func test_pursuit_announced_only_after_real_departure_and_follows_one_visible_edge() -> void:
	var turn := _pursuit_turn(2)
	assert_false(
		turn.schedule_order("p5_follow_0_0", 2, "union", PackedStringArray(["start", "camp"])),
		"caller cannot forge a witnessed order"
	)
	_witness_bypass(turn)
	assert_true((turn.write()["orders"] as Array).is_empty(), "no pursuit at plan time")
	assert_true(turn.witnessed_pursuit().is_empty())
	var whole := _saved(turn)
	assert_true(whole != null)
	if whole == null:
		return
	assert_eq(whole.advance(15), 15)
	assert_eq(turn.advance(1), 1)
	assert_eq(turn.position("union"), {"node": "start"}, "reaction controlled by authored delay")
	var pursuit := turn.witnessed_pursuit()
	assert_eq(
		pursuit,
		{
			"enemy": "union",
			"seen_minute": 0,
			"due_minute": 2,
			"arrival_minute": 11,
			"from": "start",
			"to": "ford",
		}
	)
	var reopened := _saved(turn)
	assert_true(reopened != null)
	if reopened == null:
		return
	assert_eq(reopened.witnessed_pursuit(), pursuit)
	assert_eq(reopened.advance(2), 2)
	assert_eq(
		reopened.position("union"),
		{
			"from": "start",
			"to": "ford",
			"elapsed": 1,
			"duration": 9,
		}
	)
	assert_eq(reopened.advance(12), 12)
	assert_eq(reopened.write(), whole.write(), "facade replay with whole-minute time is exact")
	assert_eq(reopened.position("union"), {"node": "ford"}, "no copy of unknown waypoint")
	assert_eq(reopened.position("player"), {"node": "hill"})
	assert_eq(reopened.order_receipts().size(), 1)
	assert_eq(reopened.order_receipts()[0]["status"], "accepted")


func test_pursuit_yields_to_existing_authored_order_on_the_same_minute() -> void:
	var turn := _pursuit_turn(2)
	assert_true(
		turn.schedule_order("zz_authored", 2, "union", PackedStringArray(["start", "camp"])),
		"author priority does not depend on lexical position"
	)
	_witness_bypass(turn)
	assert_eq(turn.advance(15), 15)
	assert_eq(turn.order_receipts().size(), 1)
	assert_eq(turn.order_receipts()[0]["id"], "zz_authored")
	assert_eq(turn.position("union"), {"node": "camp"})
	assert_true(turn.witnessed_pursuit().is_empty())


func test_pursuit_refuses_if_npc_vacates_origin_after_witnessed_departure() -> void:
	var turn := _pursuit_turn(3)
	_witness_bypass(turn)
	assert_eq(turn.advance(1), 1)
	var report := turn.witnessed_pursuit()
	assert_eq(report.get("due_minute"), 3)
	_plan(turn, "union", ["start", "camp"])
	assert_eq(turn.advance(5), 5)
	assert_eq(turn.position("union"), {"node": "camp"})
	assert_eq(turn.order_receipts().size(), 1)
	assert_eq(turn.order_receipts()[0]["status"], "rejected")
	assert_eq(turn.witnessed_pursuit(), report, "unseen refusal does not alter last-known forecast")
	assert_true(_saved(turn) != null)


func test_pursuit_unconfigured_or_without_witness_cannot_copy_player_intent() -> void:
	var disabled := _pursuit_turn(0)
	_witness_bypass(disabled)
	assert_eq(disabled.advance(20), 20)
	assert_true(disabled.order_receipts().is_empty())
	var distant := StrategicTurn.start(_road_map(), {"player": "start", "union": "hill"})
	assert_true(distant.configure_encounters("player", PackedStringArray(["union"]), 2))
	_plan(distant, "player", ["start", "camp", "mill"])
	assert_eq(distant.advance(20), 20)
	assert_true(distant.order_receipts().is_empty())
	assert_true(distant.witnessed_pursuit().is_empty())


func test_arrival_estimate_matches_only_final_queued_destination() -> void:
	var turn := _turn(_road_map(), "mill")
	assert_eq(turn.minutes_until_arrival("player", "start"), -1)
	assert_eq(turn.minutes_until_arrival("unknown", "hill"), -1)
	_plan(turn, "player", ["start", "ford", "hill"])
	assert_eq(turn.minutes_until_arrival("player", "ford"), -1)
	assert_eq(turn.minutes_until_arrival("player", "hill"), 12)
	assert_eq(turn.advance(5), 5)
	assert_eq(turn.minutes_until_arrival("player", "hill"), 7)
	assert_eq(turn.advance(7), 7)
	assert_eq(turn.minutes_until_arrival("player", "hill"), -1)
