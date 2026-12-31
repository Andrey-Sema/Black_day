extends TestCase


func test_retreat_losses_do_not_touch_historic_wounds() -> void:
	var roster := StrategicArmyRoster.read(
		{
			"v": 1,
			"army": "column",
			"day": 1,
			"next_id": 3,
			"squads":
			[
				{
					"id": 1,
					"kind": "archer",
					"fit": 5,
					"wounded": [9, 10],
					"gear": 0,
					"xp": 0,
					"options": {}
				},
				{
					"id": 2,
					"kind": "swordsman",
					"fit": 4,
					"wounded": [],
					"gear": 0,
					"xp": 0,
					"options": {}
				}
			]
		}
	)
	assert_true(roster != null)
	if roster == null:
		return
	# Synthetic arithmetic fixture only. Native defeat and exact signing flow
	# are exercised in the real multi-day test; no authored balance is used here.
	var raw := {
		"v": 1,
		"roster": roster.digest_at(1),
		"finance":
		{
			"gold_open": 11,
			"gold_spent": 3,
			"gold_local_credits": 0,
			"gold_return": 8,
			"gold_rows": [[1, "build", -3]],
			"powder_open": 9,
			"powder_spent": 6,
			"powder_lost": 0,
			"powder_return": 3
		},
		"squads": [[1, "archer", 5, 1, 2, 1, 1, 1, 0], [2, "swordsman", 4, 3, 0, 0, 1, 2, 0]]
	}
	var facts := StoryOperationReturn.read(raw)
	assert_true(facts != null)
	if facts == null:
		return
	var request := StoryOperationRequest.make("op_test", "column", "battle_test", "node_test", 1)
	var result := StoryOperationResult._issue(
		"run_test",
		"slot_test",
		request,
		1,
		"lost",
		9,
		"defense-v22:" + "a".repeat(64),
		null,
		{"strategic": facts}
	)
	assert_true(result != null)
	if result == null:
		return
	var quote := StoryOperationRetreat.quote(result)
	assert_eq(quote["people_open"], 9)
	assert_eq(quote["people_native_lost"], 2)
	assert_eq(quote["people_extra_lost"], 3)
	assert_eq(quote["people_lost"], 5)
	assert_eq(quote["gold_lost"], 6)
	assert_eq(quote["powder_lost"], 6)
	var after := roster.after_operation(result, 2, 2, true)
	assert_true(after != null)
	if after == null:
		return
	var rows := after.squads()
	assert_eq(rows[0]["wounded"], [4, 9, 10])
	assert_eq(rows[0]["fit"], 0)
	assert_eq(rows[1]["fit"], 3)
	assert_eq(result.strategic.write(), facts.write(), "native receipt is unchanged")
