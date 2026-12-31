extends TestCase
## Fixed test-only accounts and prices. Battle-signature fixtures exercise the
## typed boundary, not the actual native engine (covered by the operation suite).

const RUN := "qa_run"
const SLOT := "qa_slot"
const PROOF := "defense-v1:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const PLAYER := "qa_player"
const FORT := "qa_fort_stock"
const MAX := StrategicTreasuryWire.MAX_BALANCE


static func _request(operation_id: String = "op_1", day: int = 1) -> StoryOperationRequest:
	return StoryOperationRequest.make(operation_id, "army_1", "qa_defense", "qa_fort", day)


static func _setup() -> StrategicTreasury:
	return (
		StrategicTreasury
		. start(
			{PLAYER: {"gold": 1000, "powder": 30}, FORT: {"wood": 10, "powder": 7}},
			{"mill": {"gold": 40}, "town": {"gold": 60}, "fort": {"powder": 2}},
		)
	)


static func _grant(source: String, account: String, amounts: Dictionary) -> Dictionary:
	return {"source": source, "account": account, "amounts": amounts}


func test_same_day_distinct_holding_income_and_materials_once() -> void:
	var ledger := _setup()
	var grants := [
		_grant("town", PLAYER, {"gold": 60}),
		_grant("mill", PLAYER, {"gold": 40}),
		_grant("fort", FORT, {"powder": 2}),
	]
	assert_true(ledger.post_dawn(2, grants))
	assert_eq(ledger.balance(PLAYER), 1100)
	assert_eq(ledger.balance(FORT, "powder"), 9)
	assert_eq(ledger.balance(PLAYER, "powder"), 30)
	var before := ledger.write()
	assert_false(ledger.post_dawn(2, grants))
	assert_false(ledger.post_dawn(4, grants))
	assert_eq(ledger.write(), before)
	var reversed := _setup()
	grants.reverse()
	assert_true(reversed.post_dawn(2, grants))
	assert_eq(reversed.write(), before, "batch order must not affect journal bytes")
	assert_eq(StrategicTreasury.read(JSON.parse_string(JSON.stringify(before))).write(), before)


func test_misclassified_unknown_and_duplicate_grants_are_atomic() -> void:
	var ledger := _setup()
	var before := ledger.write()
	var correct := _grant("mill", PLAYER, {"gold": 40})
	for invalid: Dictionary in [
		_grant("mill", PLAYER, {"gold": 40}),
		_grant("town", PLAYER, {"gold": 61}),
		_grant("town", PLAYER, {"gold": "60"}),
		_grant("town", "not_an_account", {"gold": 60}),
		_grant("castle", PLAYER, {"gold": 60}),
		_grant("fort", FORT, {"powder": 3}),
	]:
		assert_false(ledger.post_dawn(2, [correct, invalid]))
		assert_eq(ledger.write(), before)
	assert_true(ledger.post_dawn(2, []), "a day without eligible owners still advances once")
	assert_eq(ledger.balance(PLAYER), 1000)
	assert_eq(ledger.last_dawn(), 2)


func test_only_explicit_conserving_transfers_move_booked_stock() -> void:
	var ledger := _setup()
	assert_true(ledger.transfer("cart_1", FORT, PLAYER, {"powder": 5, "wood": 2}))
	assert_eq(ledger.balance(FORT, "powder"), 2)
	assert_eq(ledger.balance(PLAYER, "powder"), 35)
	assert_eq(ledger.balance(FORT, "wood"), 8)
	assert_eq(ledger.balance(PLAYER, "wood"), 2)
	var before := ledger.write()
	assert_false(ledger.transfer("cart_1", FORT, PLAYER, {"powder": 1}))
	assert_false(ledger.transfer("cart_2", FORT, PLAYER, {"powder": 3, "wood": 1}))
	assert_false(ledger.transfer("cart_3", PLAYER, PLAYER, {"gold": 1}))
	assert_false(ledger.transfer("cart_4", PLAYER, FORT, {"gold": -1}))
	assert_eq(ledger.write(), before)
	var reopened := StrategicTreasury.read(before)
	assert_false(reopened.transfer("cart_1", FORT, PLAYER, {"powder": 1}))


func test_hold_reduces_free_balance_and_releases_only_signed_match_once() -> void:
	var ledger := _setup()
	var request := _request()
	assert_true(ledger.reserve(request, PLAYER, {"gold": 800, "powder": 11}, RUN, SLOT))
	assert_eq(ledger.balance(PLAYER), 200)
	assert_eq(ledger.balance(PLAYER, "powder"), 19)
	assert_eq(ledger.active_count(), 1)
	assert_eq(ledger.operation_status("op_1"), "reserved")
	assert_eq(ledger.reservation("op_1")["request"], request.write())
	var data := ledger.write()
	var wrong := StoryOperationCancellation._issue("other_run", SLOT, request, PROOF)
	assert_false(ledger.cancel(wrong))
	wrong = StoryOperationCancellation._issue(RUN, "other_slot", request, PROOF)
	assert_false(ledger.cancel(wrong))
	wrong = StoryOperationCancellation._issue(RUN, SLOT, _request("op_1", 2), PROOF)
	assert_false(ledger.cancel(wrong))
	assert_false(ledger.reserve(_request("op_2"), PLAYER, {"gold": 1}, RUN, SLOT))
	assert_false(ledger.transfer("not_free", PLAYER, FORT, {"gold": 201}))
	assert_eq(ledger.write(), data)
	var restored := StrategicTreasury.read(JSON.parse_string(JSON.stringify(data)))
	var cancel := StoryOperationCancellation._issue(RUN, SLOT, request, PROOF)
	assert_true(restored.cancel(cancel))
	assert_eq(restored.balance(PLAYER), 1000)
	assert_eq(restored.balance(PLAYER, "powder"), 30)
	assert_eq(restored.active_count(), 0)
	assert_eq(restored.operation_status("op_1"), "cancelled")
	assert_false(restored.cancel(cancel))
	assert_false(restored.reserve(request, PLAYER, {"gold": 1}, RUN, SLOT))
	assert_true(restored.continues_from(ledger))
	assert_false(ledger.continues_from(restored))


func test_reserve_capacity_accounts_for_escrow_on_dawn_and_transfer() -> void:
	var ledger := StrategicTreasury.start(
		{PLAYER: {"gold": MAX - 1}, FORT: {"gold": 5}}, {"town": {"gold": 2}}
	)
	assert_true(ledger.reserve(_request(), PLAYER, {"gold": MAX - 2}, RUN, SLOT))
	var before := ledger.write()
	assert_eq(ledger.balance(PLAYER), 1)
	assert_false(ledger.post_dawn(2, [_grant("town", PLAYER, {"gold": 2})]))
	assert_false(ledger.transfer("cart_1", FORT, PLAYER, {"gold": 2}))
	assert_eq(ledger.write(), before)
	assert_true(ledger.transfer("cart_2", FORT, PLAYER, {"gold": 1}))
	var cancel := StoryOperationCancellation._issue(RUN, SLOT, _request(), PROOF)
	assert_true(ledger.cancel(cancel))
	assert_eq(ledger.balance(PLAYER), MAX)


func test_claim_without_bound_funding_keeps_the_reservation() -> void:
	var ledger := _setup()
	var request := _request()
	assert_true(ledger.reserve(request, PLAYER, {"gold": 800}, RUN, SLOT))
	var old_receipt := StoryOperationResult._issue(RUN, SLOT, request, 0, "held", 10, PROOF)
	assert_false(ledger.settle(old_receipt), "legacy battle proof is not a funding receipt")
	assert_false(ledger.reserve(_request("op_2"), PLAYER, {"metal": 0}, RUN, SLOT))
	assert_eq(ledger.balance(PLAYER), 200)
	assert_eq(ledger.operation_status("op_1"), "reserved")


func test_balance_cannot_overdraw_or_change_resource_cardinality_under_hold() -> void:
	var ledger := (
		StrategicTreasury
		. start(
			{
				PLAYER:
				{
					"gold": 5,
					"powder": 1,
					"wood": 1,
					"stone": 1,
					"metal": 1,
					"food": 1,
					"leather": 1,
					"cloth": 1,
				},
				FORT: {"new_mat": 1},
			}
		)
	)
	assert_false(ledger.reserve(_request(), PLAYER, {"gold": 6}, RUN, SLOT))
	assert_true(ledger.reserve(_request(), PLAYER, {"gold": 5}, RUN, SLOT))
	assert_false(ledger.transfer("cart_1", FORT, PLAYER, {"new_mat": 1}))
	assert_true(ledger.cancel(StoryOperationCancellation._issue(RUN, SLOT, _request(), PROOF)))
	assert_eq(ledger.balance(PLAYER), 5)
	assert_eq(ledger.balance(FORT, "new_mat"), 1)


func test_read_rejects_bad_segments_escrow_and_duplicate_operations() -> void:
	var ledger := _setup()
	assert_true(ledger.post_dawn(2, [_grant("mill", PLAYER, {"gold": 40})]))
	assert_true(ledger.reserve(_request("op_1", 2), PLAYER, {"gold": 800}, RUN, SLOT))
	var original := ledger.write()
	var bad := original.duplicate(true)
	bad["segments"][0][0][2] = "0!"
	assert_eq(StrategicTreasury.read(bad), null)
	bad = original.duplicate(true)
	bad["segments"][0][0][2] = 0
	assert_eq(StrategicTreasury.read(bad), null, "an index cannot reference a future pattern")
	bad = original.duplicate(true)
	bad["segments"][0][1][5]["gold"] = 4000
	assert_eq(StrategicTreasury.read(bad), null)
	bad = original.duplicate(true)
	var first_segment: Array = bad["segments"][0]
	var duplicate: Array = first_segment[1]
	first_segment.append(duplicate.duplicate(true))
	assert_eq(StrategicTreasury.read(bad), null)
	bad = original.duplicate(true)
	var malformed_segments: Array = bad["segments"]
	malformed_segments.append([])
	assert_eq(StrategicTreasury.read(bad), null)
	bad = original.duplicate(true)
	bad["seed_balances"][PLAYER]["gold"] = "1000"
	assert_eq(StrategicTreasury.read(bad), null)
	assert_eq(ledger.write(), original, "returned envelope is not an editable ledger")


func test_long_campaign_does_not_drop_the_first_segments() -> void:
	var known: Dictionary = {}
	var grants: Array[Dictionary] = []
	for i in 40:
		var source := "holding_%02d" % i
		known[source] = {"gold": 2}
		grants.append(_grant(source, PLAYER, {"gold": 2}))
	var ledger := StrategicTreasury.start({PLAYER: {"gold": 1000}}, known)
	assert_true(ledger.post_dawn(2, grants))
	var first := StrategicTreasury.read(ledger.write())
	for day in range(3, 2923):
		if not ledger.post_dawn(day, grants):
			fail("strict cap rejected legal day %d" % day)
			return
	assert_eq(ledger.balance(PLAYER), 1000 + 2921 * 40 * 2)
	var wire := JSON.stringify(ledger.write())
	assert_true(wire.to_utf8_buffer().size() < StrategicTreasury.MAX_BYTES)
	var restored := StrategicTreasury.read(JSON.parse_string(wire))
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(JSON.stringify(restored.write()), wire)
	assert_true(restored.continues_from(first))
	assert_eq(restored.last_dawn(), 2922)
	assert_false(restored.post_dawn(2922, grants))


func test_gold_and_powder_are_escrowed_and_returned_to_their_original_accounts() -> void:
	var ledger := _setup()
	var request := _request()
	var before := ledger.write()
	assert_false(
		ledger.reserve_from(request, {"gold": PLAYER}, {"gold": 600, "powder": 5}, RUN, SLOT)
	)
	assert_false(
		ledger.reserve_from(
			request,
			{"gold": PLAYER, "powder": "remote_stock"},
			{"gold": 600, "powder": 5},
			RUN,
			SLOT
		)
	)
	assert_false(
		ledger.reserve_from(
			request, {"gold": PLAYER, "powder": FORT}, {"gold": 600, "powder": 8}, RUN, SLOT
		)
	)
	assert_eq(ledger.write(), before)
	assert_true(
		ledger.reserve_from(
			request, {"gold": PLAYER, "powder": FORT}, {"gold": 600, "powder": 5}, RUN, SLOT
		)
	)
	assert_eq(ledger.reservation("op_1")["accounts"], {"gold": PLAYER, "powder": FORT})
	assert_eq(ledger.balance(PLAYER), 400)
	assert_eq(ledger.balance(PLAYER, "powder"), 30)
	assert_eq(ledger.balance(FORT, "powder"), 2)
	var restored := StrategicTreasury.read(JSON.parse_string(JSON.stringify(ledger.write())))
	assert_true(restored.cancel(StoryOperationCancellation._issue(RUN, SLOT, request, PROOF)))
	assert_eq(restored.balance(PLAYER), 1000)
	assert_eq(restored.balance(PLAYER, "powder"), 30)
	assert_eq(restored.balance(FORT, "powder"), 7)


func test_near_quota_reopens_exactly_and_reserved_terminal_still_fits() -> void:
	var account_a := "a_01234567890123456789012345"
	var account_b := "b_01234567890123456789012345"
	var treasury := StrategicTreasury.start({account_a: {"gold": 10}, account_b: {"gold": 10}})
	var count := 0
	var request := _request()
	assert_true(treasury.reserve(request, account_a, {"gold": 1}, RUN, SLOT))
	for i in StrategicTreasury.MAX_ROWS:
		var row_id := "t%027d" % i
		var source := account_a if i % 2 == 0 else account_b
		var target := account_b if i % 2 == 0 else account_a
		if not treasury.transfer(row_id, source, target, {"gold": 1}):
			break
		count += 1
	assert_true(count > 3000, "quota is exercised with actual journal bytes")
	var text := JSON.stringify(treasury.write())
	# Parsed JSON numbers can be integral floats. Read enforces the canonical wire
	# bound, not an expanded re-stringification of that runtime representation.
	var restored := StrategicTreasury.read(JSON.parse_string(text))
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(JSON.stringify(restored.write()), text)
	assert_true(restored.cancel(StoryOperationCancellation._issue(RUN, SLOT, request, PROOF)))
	assert_eq(restored.balance(account_a) + restored.balance(account_b), 20)


func test_repeat_transfer_patterns_keep_original_full_history_and_ids() -> void:
	var ledger := _setup()
	assert_true(ledger.transfer("cart_1", FORT, PLAYER, {"powder": 1}))
	var old := ledger.write()
	# A v1 envelope produced before pattern compression kept every full row.
	var segment: Array = old["segments"][0]
	segment.append(["t", "cart_2", FORT, PLAYER, {"powder": 1}])
	var reopened := StrategicTreasury.read(old)
	assert_true(reopened != null)
	if reopened == null:
		return
	assert_eq(reopened.write(), old)
	assert_true(reopened.transfer("cart_3", FORT, PLAYER, {"powder": 1}))
	assert_eq(reopened.balance(FORT, "powder"), 4)
	assert_false(reopened.transfer("cart_2", FORT, PLAYER, {"powder": 1}))
	var current := reopened.write()
	assert_eq(current["segments"][0][2], ["t", "cart_3", 0])
	assert_eq(StrategicTreasury.read(JSON.parse_string(JSON.stringify(current))).write(), current)
	var bad := current.duplicate(true)
	bad["segments"][0][2][2] = 1
	assert_eq(StrategicTreasury.read(bad), null, "cannot reference an unknown pattern")
	bad = current.duplicate(true)
	bad["segments"][0][2][1] = "cart_2"
	assert_eq(StrategicTreasury.read(bad), null)


func test_two_daily_payments_for_eight_years_survive_row_quota() -> void:
	var ledger := StrategicTreasury.start(
		{PLAYER: {"gold": 100}, FORT: {}, "qa_wages": {}}, {"tax": {"gold": 3}}
	)
	var grants := [_grant("tax", PLAYER, {"gold": 3})]
	for day in range(2, 2924):
		if (
			not ledger.post_dawn(day, grants)
			or not ledger.transfer("t%027d" % (2 * day), PLAYER, FORT, {"gold": 1})
			or not ledger.transfer("t%027d" % (2 * day + 1), PLAYER, "qa_wages", {"gold": 1})
		):
			fail("legal payment refused day %d" % day)
			return
	var text := JSON.stringify(ledger.write())
	assert_true(text.to_utf8_buffer().size() <= StrategicTreasury.MAX_BYTES)
	var restored := StrategicTreasury.read(JSON.parse_string(text))
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(JSON.stringify(restored.write()), text)
	assert_eq(restored.balance(PLAYER), 3022)
	assert_eq(restored.balance(FORT), 2922)
	assert_eq(restored.balance("qa_wages"), 2922)
	assert_false(restored.transfer("t%027d" % 4, PLAYER, FORT, {"gold": 1}))


func test_only_listed_rewards_are_shared_and_never_more_than_earned() -> void:
	var evidence := {"gold_rows": [[1, "assault", 101], [1, "income", 900], [1, "hire", -300]]}
	var known: Array = ["assault", "income"]
	var ledger := StrategicTreasury.start({PLAYER: {"gold": 10}}, {}, 1, known, {"assault": 50})
	assert_true(ledger != null)
	assert_eq(ledger.reward_of(evidence), 50)
	var plain := StrategicTreasury.start({PLAYER: {"gold": 10}}, {}, 1, known)
	assert_eq(plain.reward_of(evidence), 0)
	assert_false(plain.continues_from(ledger), "the share cannot change inside a slot")
	assert_eq(StrategicTreasury.read(ledger.write()).reward_of(evidence), 50)
	for wrong: Dictionary in [{"ransom": 50}, {"assault": 0}, {"assault": 101}, {"assault": "50"}]:
		assert_true(StrategicTreasury.start({PLAYER: {}}, {}, 1, known, wrong) == null)
