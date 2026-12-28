extends TestCase
## Isolated authoring fixtures. Unit receipts are signed with the test issuer; the
## separate operation bridge demo checks live native provenance at its boundary.

const RUN := "qa_run"
const SLOT := "qa_slot"
const ARMY := "qa_army"
const DIGEST := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const ASSAULT_PROOF := "siege-v18:" + DIGEST
const DEFENSE_PROOF := "defense-v22:" + DIGEST


static func _map(a: int = 20) -> StrategicRoadMap:
	return (
		StrategicRoadMap
		. read(
			{
				"nodes": ["yard", "keep", "hill"],
				"roads": [{"a": "yard", "b": "keep", "minutes": a}],
			}
		)
	)


static func _policy(
	id: String, site: String, before: Array[String], after: Array[String], trigger: Dictionary
) -> Dictionary:
	return {
		"id": id,
		"site": site,
		"from_title": before[0],
		"from_controller": before[1],
		"to_title": after[0],
		"to_controller": after[1],
		"trigger": trigger,
	}


static func _authoring() -> Dictionary:
	return {
		"version": 1,
		"actors": {"red": "red_treasury", "blue": "blue_treasury"},
		"sites":
		[
			{
				"id": "yard_site",
				"node": "yard",
				"title": "red",
				"controller": "red",
				"stock": "yard_stock",
				"yields":
				[
					{
						"source": "yard_rent",
						"beneficiary": "title",
						"access": "aligned",
						"amounts": {"gold": 60}
					},
				],
			},
			{
				"id": "keep_site",
				"node": "keep",
				"title": "blue",
				"controller": "blue",
				"stock": "keep_stock",
				"yields":
				[
					{
						"source": "keep_rent",
						"beneficiary": "controller",
						"access": "aligned",
						"amounts": {"gold": 40}
					},
					{
						"source": "keep_grain",
						"beneficiary": "stock",
						"access": "controlled",
						"amounts": {"food": 2}
					},
				],
			},
		],
		"policies":
		[
			_policy(
				"occupy_keep",
				"keep_site",
				["blue", "blue"],
				["blue", "red"],
				{"mission": "take_keep", "mode": "assault", "ending": "won"}
			),
			_policy(
				"release_keep",
				"keep_site",
				["blue", "red"],
				["blue", "blue"],
				{"mission": "release_keep", "mode": "defense", "ending": "lost"}
			),
			_policy(
				"grant_title",
				"keep_site",
				["blue", "red"],
				["red", "red"],
				{"occurrence": "council_grant", "option": "confirm_grant"}
			),
			_policy(
				"evacuate_yard",
				"yard_site",
				["red", "red"],
				["red", ""],
				{"mission": "leave_yard", "mode": "defense", "ending": "evacuated"}
			),
			_policy(
				"lose_yard",
				"yard_site",
				["red", "red"],
				["red", "blue"],
				{"mission": "hold_yard", "mode": "defense", "ending": "lost"}
			),
		],
	}


static func _catalog() -> StrategicHoldingCatalog:
	return StrategicHoldingCatalog.read(_map(), _authoring())


static func _request(id: String, mission: String, node: String, day: int) -> StoryOperationRequest:
	return StoryOperationRequest.make(id, ARMY, mission, node, day)


static func _issue(
	request: StoryOperationRequest,
	winner: int,
	ending: String,
	proof: String,
	run: String = RUN,
	slot: String = SLOT
) -> StoryOperationResult:
	return StoryOperationResult._issue(run, slot, request, winner, ending, 410, proof)


static func _grant_rows(holdings: StrategicHoldings) -> Dictionary:
	var by_source := {}
	for row: Dictionary in holdings.dawn_grants():
		by_source[str(row["source"])] = row
	return by_source


func test_authoring_is_canonical_map_scoped_and_does_not_alias_input() -> void:
	var data := _authoring()
	var catalog := StrategicHoldingCatalog.read(_map(), data)
	if catalog == null:
		fail("Valid authored holdings should be accepted")
		return
	var initial := JSON.stringify(catalog.write())
	var sites: Array = data["sites"]
	var policies: Array = data["policies"]
	sites.reverse()
	policies.reverse()
	var second := StrategicHoldingCatalog.read(_map(), data)
	assert_true(second != null)
	assert_eq(second.identity(), catalog.identity())
	assert_eq(JSON.stringify(second.write()), initial)
	assert_true(StrategicHoldingCatalog.read(_map(21), data).identity() != catalog.identity())
	var returned := catalog.policy("occupy_keep")
	returned["to_controller"] = "blue"
	var yielded := catalog.income_rules()
	var amount: Dictionary = yielded["keep_rent"]
	amount["gold"] = 9999
	assert_eq(JSON.stringify(catalog.write()), initial)
	assert_eq(catalog.choice_policy_ids(), PackedStringArray(["grant_title"]))
	assert_eq(catalog.account_locations(), {"keep_stock": "keep", "yard_stock": "yard"})


func test_authoring_refuses_invalid_sites_accounts_and_income_provenance() -> void:
	for field: String in ["id", "node", "stock", "title", "controller"]:
		var data := _authoring()
		var sites: Array = data["sites"]
		var first: Dictionary = sites[0]
		var second: Dictionary = sites[1]
		second[field] = first[field] if field in ["id", "node", "stock"] else "unknown"
		assert_true(StrategicHoldingCatalog.read(_map(), data) == null, field)
	for field: String in ["amounts", "beneficiary", "access", "source"]:
		var data := _authoring()
		var sites: Array = data["sites"]
		var keep: Dictionary = sites[1]
		var grants: Array = keep["yields"]
		var rent: Dictionary = grants[0]
		match field:
			"amounts":
				rent[field] = {"gold": "40"}
			"beneficiary":
				rent[field] = "stock"
			"access":
				rent[field] = "magic"
			"source":
				rent[field] = "yard_rent"
		assert_true(StrategicHoldingCatalog.read(_map(), data) == null, field)
	var collision := _authoring()
	var actors: Dictionary = collision["actors"]
	actors["red"] = "yard_stock"
	assert_true(StrategicHoldingCatalog.read(_map(), collision) == null)


func test_capture_changes_control_but_neither_title_nor_warehouse_location() -> void:
	var holdings := StrategicHoldings.start(_catalog())
	var before := _grant_rows(holdings)
	assert_eq(before.size(), 3)
	assert_eq(
		before["yard_rent"],
		{"source": "yard_rent", "account": "red_treasury", "amounts": {"gold": 60}}
	)
	assert_eq(
		before["keep_rent"],
		{"source": "keep_rent", "account": "blue_treasury", "amounts": {"gold": 40}}
	)
	assert_eq(holdings.stock_account("keep_site", "blue"), "keep_stock")
	assert_eq(holdings.stock_account("keep_site", "red"), "")
	var request := _request("op_1", "take_keep", "keep", 4)
	var won := _issue(request, 1, "won", ASSAULT_PROOF)
	assert_true(holdings.apply_operation("occupy_keep", won, RUN, SLOT, request, 5))
	assert_eq(holdings.latest_change_day(), 5)
	assert_eq(holdings.title_of("keep_site"), "blue")
	assert_eq(holdings.controller_of("keep_site"), "red")
	assert_eq(holdings.stock_account("keep_site", "red"), "keep_stock")
	assert_eq(holdings.stock_account("keep_site", "blue"), "")
	assert_eq(holdings.site_at("keep"), "keep_site")
	var after := _grant_rows(holdings)
	assert_false(after.has("keep_rent"), "aligned taxes stop during occupation")
	assert_eq(after["keep_grain"], before["keep_grain"], "same local account; no teleport")
	assert_eq(after["yard_rent"], before["yard_rent"], "other holdings remain independent")


func test_title_grant_requires_the_exact_committed_choice() -> void:
	var holdings := StrategicHoldings.start(_catalog())
	var request := _request("op_1", "take_keep", "keep", 4)
	assert_true(
		holdings.apply_operation(
			"occupy_keep", _issue(request, 1, "won", ASSAULT_PROOF), RUN, SLOT, request, 4
		)
	)
	var before := JSON.stringify(holdings.write())
	var wrong := StoryCampaignState.new()
	assert_true(wrong.record_choice("council_grant", "deny_grant"))
	assert_false(holdings.apply_choice("grant_title", wrong, 4))
	assert_eq(JSON.stringify(holdings.write()), before)
	var selected := StoryCampaignState.new()
	assert_true(selected.record_choice("council_grant", "confirm_grant"))
	assert_false(holdings.apply_choice("grant_title", selected, 3), "cannot backdate")
	assert_true(holdings.apply_choice("grant_title", selected, 4))
	assert_true(holdings.applied_policy("grant_title"))
	assert_false(holdings.apply_choice("grant_title", selected, 4))
	assert_true(holdings.choices_match(selected))
	assert_false(holdings.choices_match(wrong))
	assert_eq(holdings.title_of("keep_site"), "red")
	assert_eq(holdings.controller_of("keep_site"), "red")
	var row: Dictionary = _grant_rows(holdings)["keep_rent"]
	assert_eq(row["account"], "red_treasury")
	assert_eq(holdings.stock_account("keep_site", "red"), "keep_stock")


func test_unapproved_receipts_leave_state_byte_identical() -> void:
	var holdings := StrategicHoldings.start(_catalog())
	var base := JSON.stringify(holdings.write())
	var req := _request("op_1", "take_keep", "keep", 4)
	var wrong_map := _request("op_1", "take_keep", "hill", 4)
	var wrong_mission := _request("op_1", "take_other", "keep", 4)
	for order: StoryOperationRequest in [wrong_map, wrong_mission]:
		assert_false(
			holdings.apply_operation(
				"occupy_keep", _issue(order, 1, "won", ASSAULT_PROOF), RUN, SLOT, order, 4
			)
		)
	for result: StoryOperationResult in [
		_issue(req, 0, "won", DEFENSE_PROOF),
		_issue(req, 0, "lost", ASSAULT_PROOF),
		_issue(req, 1, "won", ASSAULT_PROOF, "another_run"),
		_issue(req, 1, "won", ASSAULT_PROOF, RUN, "another_slot"),
	]:
		assert_false(holdings.apply_operation("occupy_keep", result, RUN, SLOT, req, 4))
	var edited := _issue(req, 1, "won", ASSAULT_PROOF)
	edited.ticks += 1
	assert_false(holdings.apply_operation("occupy_keep", edited, RUN, SLOT, req, 4))
	assert_false(
		holdings.apply_operation(
			"occupy_keep", _issue(req, 1, "won", ASSAULT_PROOF), RUN, SLOT, req, 3
		)
	)
	assert_eq(JSON.stringify(holdings.write()), base)


func test_defeat_and_evacuation_are_different_authored_control_changes() -> void:
	for definition: Array in [
		["lose_yard", "hold_yard", "lost", "blue"], ["evacuate_yard", "leave_yard", "evacuated", ""]
	]:
		var holdings := StrategicHoldings.start(_catalog())
		var request := _request("op_2", str(definition[1]), "yard", 7)
		var winner := 1 if definition[2] == "lost" else 0
		var receipt := _issue(request, winner, str(definition[2]), DEFENSE_PROOF)
		assert_true(holdings.apply_operation(str(definition[0]), receipt, RUN, SLOT, request, 7))
		assert_eq(holdings.controller_of("yard_site"), definition[3])
		assert_eq(holdings.title_of("yard_site"), "red")
		assert_eq(holdings.stock_account("yard_site", "red"), "")
		assert_eq(holdings.stock_account("yard_site", "blue"), "yard_stock" if winner == 1 else "")
		assert_false(_grant_rows(holdings).has("yard_rent"))


func test_operation_cannot_transfer_legal_title_or_author_two_outcomes() -> void:
	var data := _authoring()
	var policies: Array = data["policies"]
	var capture: Dictionary = policies[0]
	capture["to_title"] = "red"
	assert_true(StrategicHoldingCatalog.read(_map(), data) == null)
	capture["to_title"] = "blue"
	var ambiguous := capture.duplicate(true)
	ambiguous["id"] = "other_capture"
	ambiguous["to_controller"] = ""
	policies.append(ambiguous)
	assert_true(StrategicHoldingCatalog.read(_map(), data) == null)
	policies.pop_back()
	var trigger: Dictionary = capture["trigger"]
	trigger.erase("mode")
	assert_true(StrategicHoldingCatalog.read(_map(), data) == null)


func test_history_survives_reopen_and_disallows_older_result_replay() -> void:
	var catalog := _catalog()
	var holdings := StrategicHoldings.start(catalog)
	var initial := StrategicHoldings.start(catalog)
	var req := _request("op_legacy", "take_keep", "keep", 3)
	var old := _issue(req, 1, "won", ASSAULT_PROOF)
	assert_true(holdings.apply_operation("occupy_keep", old, RUN, SLOT, req, 3))
	var later := _request("op_next", "release_keep", "keep", 4)
	assert_true(
		holdings.apply_operation(
			"release_keep", _issue(later, 1, "lost", DEFENSE_PROOF), RUN, SLOT, later, 4
		)
	)
	var bytes := JSON.stringify(holdings.write())
	var reopened := StrategicHoldings.read(catalog, DataConvert.parse_json(bytes))
	if reopened == null:
		fail("Valid holdings history must reopen")
		return
	assert_eq(reopened.controller_of("keep_site"), "blue")
	assert_eq(JSON.stringify(reopened.write()), bytes)
	assert_true(reopened.preserves_history_of(initial))
	assert_false(initial.preserves_history_of(reopened))
	assert_false(reopened.apply_operation("occupy_keep", old, RUN, SLOT, req, 5))
	assert_eq(JSON.stringify(reopened.write()), bytes)
	assert_true(
		(
			StrategicHoldings.read(
				StrategicHoldingCatalog.read(_map(21), _authoring()), reopened.write()
			)
			== null
		)
	)
	var malformed := reopened.write()
	var rows: Array = malformed["history"]
	rows.reverse()
	assert_true(StrategicHoldings.read(catalog, malformed) == null)


func test_full_history_budget_reopens_without_pruning_earliest_receipt() -> void:
	var catalog := _catalog()
	var holdings := StrategicHoldings.start(catalog)
	for i: int in StrategicHoldings.MAX_HISTORY:
		var capture := i % 2 == 0
		var mission := "take_keep" if capture else "release_keep"
		var request := _request("op_%025d" % i, mission, "keep", 7 * (i + 1))
		var ending := "won" if capture else "lost"
		var proof := ASSAULT_PROOF if capture else DEFENSE_PROOF
		var policy := "occupy_keep" if capture else "release_keep"
		assert_true(
			holdings.apply_operation(
				policy, _issue(request, 1, ending, proof), RUN, SLOT, request, request.day
			),
			"transition %d" % i
		)
	var text := JSON.stringify(holdings.write())
	assert_true(text.to_utf8_buffer().size() <= StrategicHoldings.MAX_WIRE_BYTES)
	var last := StrategicHoldings.read(catalog, DataConvert.parse_json(text))
	assert_true(last != null)
	assert_eq(JSON.stringify(last.write()), text)
	var next := _request("op_full", "take_keep", "keep", 6000)
	assert_false(
		last.apply_operation(
			"occupy_keep", _issue(next, 1, "won", ASSAULT_PROOF), RUN, SLOT, next, 6000
		)
	)
	assert_eq(JSON.stringify(last.write()), text)
