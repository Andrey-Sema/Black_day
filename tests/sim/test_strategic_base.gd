extends TestCase
## Fixed local training policy and roster; ordinary balance data is never the expected
## number in the mechanic tests. Only the separate production source test resolves GameDB.


static func _rules() -> StrategicBaseRules:
	return (
		StrategicBaseRules
		. read(
			{
				"v": 1,
				"node": "friendly_post",
				"building": "tiltyard",
				"from_kind": "militia",
				"to_kind": "swordsman",
				"training_days": 7,
				"min_xp": 7,
				"training_gold": 42,
				"equipment_resource": "equipment",
				"training_equipment": 2,
				"recruit_gold": 17,
				"recruit_kind": "militia",
				"recruit_men": 4,
				"max_men": 4,
				"slots": 5,
				"recruit_nodes": ["friendly_post", "river_post"],
			}
		)
	)


static func _roster(xp: int = 7, fit: int = 2) -> StrategicArmyRoster:
	return (
		StrategicArmyRoster
		. read(
			{
				"v": 1,
				"army": "column",
				"day": 1,
				"next_id": 10,
				"squads":
				[
					{
						"id": 2,
						"kind": "militia",
						"fit": fit,
						"wounded": [4, 10],
						"xp": xp,
						"gear": 0,
						"options": {"name": "First"},
					}
				],
			}
		)
	)


func test_real_policy_uses_authorized_existing_price_and_unit_hire_cost() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var rules := StrategicBaseRules.load_default(db)
	assert_empty(rules.errors)
	assert_eq(rules.training_gold, db.rules.settlement.tiltyard_price)
	assert_eq(rules.min_xp, db.rules.progress.battle_xp)
	assert_eq(rules.recruit_gold, db.get_unit(StringName(rules.recruit_kind)).cost_gold)
	assert_eq(rules.recruit_men, db.get_unit(StringName(rules.recruit_kind)).squad_size)
	var loaded := StrategicBaseRules.read(rules.write())
	assert_true(loaded != null and loaded.write() == rules.write())
	var draft: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StrategicBaseRules.PATH)
	)
	draft["to_kind"] = "nonexistent"
	assert_false(StrategicBaseRules.parse(draft, db).errors.is_empty())


func test_one_seven_day_job_preserves_stable_people_and_old_wound_dates() -> void:
	var rules := _rules()
	var base := StrategicBaseState.start()
	var roster := _roster()
	var prior := roster.write()
	var quote := rules.quote_training(base, roster, 2, "friendly_post", 1, 42, 2)
	assert_true(DataConvert.to_bool(quote["ok"]))
	assert_eq(quote["id"], "base_1")
	assert_eq(quote["gold"], 42)
	assert_eq(quote["equipment"], 2)
	assert_eq(quote["due"], 8)
	assert_eq(quote["men"], 4)
	var pending := rules.begin_training(base, roster, 2, "friendly_post", 1, 42, 2)
	assert_true(pending != null)
	assert_eq(base.serial(), 0)
	assert_eq(roster.write(), prior)
	assert_true(rules.training_locked(pending, "column", 2))
	assert_false(rules.training_locked(pending, "other", 2))
	assert_true(rules.begin_training(pending, roster, 2, "friendly_post", 1, 1000, 1000) == null)
	var reopened := StrategicBaseState.read(pending.write())
	assert_true(reopened != null and reopened.write() == pending.write())
	var normal_healing := roster.advance_to(7)
	var early := rules.advance(reopened, normal_healing, 7)
	var early_roster: StrategicArmyRoster = early["roster"]
	assert_eq(early_roster.write(), normal_healing.write())
	var day_eight := roster.advance_to(8)
	var completed := rules.advance(reopened, day_eight, 8)
	var next: StrategicArmyRoster = completed["roster"]
	var finished: StrategicBaseState = completed["base"]
	var expected := day_eight.write()
	(expected["squads"] as Array)[0]["kind"] = "swordsman"
	assert_eq(next.write(), expected)
	assert_eq(next.squads()[0]["wounded"], [10])
	assert_eq(finished.history()[0]["id"], "base_1")
	assert_eq(finished.history()[0]["completed"], 8)
	assert_false(rules.training_locked(finished, "column", 2))
	assert_eq(finished.serial(), 1)
	var again := rules.advance(finished, next, 8)
	var repeated: StrategicArmyRoster = again["roster"]
	var unchanged: StrategicBaseState = again["base"]
	assert_eq(repeated.write(), expected)
	assert_eq(unchanged.write(), finished.write())
	assert_eq(
		rules.quote_training(finished, next, 2, "friendly_post", 8, 1000, 1000)["problem"],
		"base_wrong_unit"
	)


func test_refusals_are_read_only_and_equipment_is_not_gold_or_powder() -> void:
	var rules := _rules()
	var base := StrategicBaseState.start()
	var roster := _roster()
	var before := roster.write()
	for one: Array in [
		["road", 1, 42, 2, "base_unavailable"],
		["friendly_post", 1, 41, 2, "base_gold"],
		["friendly_post", 1, 4200, 1, "base_equipment"],
		["friendly_post", 0, 42, 2, "base_invalid"],
	]:
		var quote := rules.quote_training(
			base,
			roster,
			2,
			str(one[0]),
			DataConvert.to_int(one[1]),
			DataConvert.to_int(one[2]),
			DataConvert.to_int(one[3])
		)
		assert_false(DataConvert.to_bool(quote["ok"]))
		assert_eq(quote["problem"], one[4])
	assert_eq(
		rules.quote_training(base, _roster(6), 2, "friendly_post", 1, 42, 2)["problem"],
		"base_experience"
	)
	assert_eq(
		rules.quote_training(base, _roster(7, 0), 2, "friendly_post", 1, 42, 2)["problem"],
		"base_not_ready"
	)
	assert_eq(roster.write(), before)
	assert_eq(base.serial(), 0)


func test_paid_recruit_is_a_new_id_and_cannot_restore_old_wounded_squad() -> void:
	var rules := _rules()
	var base := StrategicBaseState.start()
	var roster := _roster()
	var prior := roster.squads()[0]
	assert_eq(rules.quote_recruit(base, roster, "friendly_post", 1, 16)["problem"], "base_gold")
	assert_true(rules.recruit(base, roster, "friendly_post", 1, 16).is_empty(), "unpaid hire")
	var paid := rules.recruit(base, roster, "friendly_post", 1, 17)
	var next: StrategicArmyRoster = paid["roster"]
	var state: StrategicBaseState = paid["base"]
	assert_eq(next.squads()[0], prior)
	assert_eq(next.squads()[1]["id"], 10)
	assert_eq(next.squads()[1]["kind"], "militia")
	assert_eq(next.squads()[1]["fit"], 4)
	assert_eq(next.squads()[1]["xp"], 0)
	assert_eq(state.history()[0]["gold"], 17)
	assert_eq(state.history()[0]["action"], "recruit")
	assert_eq(rules.quote_recruit(state, next, "friendly_post", 1, 17)["id"], "base_2")
	var policy := rules.write()
	policy["slots"] = 2
	var limited := StrategicBaseRules.read(policy)
	assert_eq(limited.quote_recruit(state, next, "friendly_post", 1, 17)["problem"], "base_full")


func test_corrupt_history_or_mismatched_training_personnel_fails_closed() -> void:
	var rules := _rules()
	var base := rules.begin_training(
		StrategicBaseState.start(), _roster(), 2, "friendly_post", 1, 42, 2
	)
	var wire := base.write()
	(wire["active"] as Dictionary)["gold"] = 43
	var tampered := StrategicBaseState.read(wire)
	assert_true(tampered != null)
	assert_false(rules.valid_state(tampered))
	assert_true(rules.advance(tampered, _roster(), 8).is_empty())
	wire = base.write()
	(wire["active"] as Dictionary)["due"] = 1
	assert_true(StrategicBaseState.read(wire) == null)
	assert_true(
		rules.advance(base, _roster(7, 1), 8).is_empty(), "a job cannot replace missing people"
	)
	wire = base.write()
	wire["serial"] = 2
	assert_true(StrategicBaseState.read(wire) == null)


func test_paid_field_replenishment_uses_authored_node_but_training_stays_at_base() -> void:
	var rules := _rules()
	var roster := _roster()
	var base := StrategicBaseState.start()
	assert_eq(rules.quote_recruit(base, roster, "road", 1, 17)["problem"], "base_unavailable")
	assert_eq(
		rules.quote_training(base, roster, 2, "river_post", 1, 42, 2)["problem"], "base_unavailable"
	)
	var quote := rules.quote_recruit(base, roster, "river_post", 1, 17)
	assert_true(DataConvert.to_bool(quote["ok"]))
	assert_eq(quote["node"], "river_post")
	var result := rules.recruit(base, roster, "river_post", 1, 17)
	var next: StrategicBaseState = result["base"]
	assert_eq(next.history()[0]["node"], "river_post")
	assert_true(rules.valid_state(next))
	var policy := rules.write()
	policy["recruit_nodes"] = ["friendly_post", "friendly_post"]
	assert_true(StrategicBaseRules.read(policy) == null)
	assert_eq(rules.recruit_nodes, ["friendly_post", "river_post"])
