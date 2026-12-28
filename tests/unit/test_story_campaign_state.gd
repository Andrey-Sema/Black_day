extends TestCase


func test_confirmed_knowledge_is_not_world_truth_or_shared_across_actors() -> void:
	var state := StoryCampaignState.new()
	assert_true(state.set_fact("bridge_open", true))
	assert_true(state.fact("bridge_open"))
	assert_false(state.knows("lead", "bridge_open"), "a world fact must not grant a choice")
	assert_true(state.observe("scout", "bridge_open", "visit", "confirmed", 3))
	assert_true(state.observe("reader", "bridge_open", "scene", "confirmed", 3))
	assert_true(state.knows("scout", "bridge_open"))
	assert_true(state.knows("reader", "bridge_open"))
	assert_false(state.knows("lead", "bridge_open"), "player/other actor must not grant knowledge")
	assert_true(state.observe("lead", "bridge_open", "report_a", "rumor", 4))
	assert_false(state.knows("lead", "bridge_open"))
	assert_eq(state.observation("lead", "bridge_open").get("source"), "report_a")
	assert_true(state.observe("lead", "bridge_open", "letter", "confirmed", 5))
	assert_true(state.knows("lead", "bridge_open"))
	assert_true(state.observe("lead", "bridge_open", "correction", "confirmed", 5, false))
	assert_false(state.knows("lead", "bridge_open"), "a confirmed denial is not an affirmation")
	assert_false(state.observe("lead", "bridge_open", "old_letter", "confirmed", 4))
	assert_true(state.fact("bridge_open"), "a report does not rewrite the world")
	assert_true(state.knows("scout", "bridge_open"), "one actor's correction is not global")


func test_side_effects_and_repeated_choice_rejection_are_local() -> void:
	var state := StoryCampaignState.new()
	assert_true(state.record_choice("meeting_one", "wait"))
	assert_false(state.record_choice("meeting_one", "wait"))
	assert_false(state.record_choice("meeting_one", "leave"))
	assert_eq(state.choice_for("meeting_one"), "wait")
	assert_true(state.record_choice("meeting_two", "leave"))
	assert_true(state.set_relation("lead", "scout", "distrust"))
	assert_eq(state.relation("scout", "lead"), "")
	assert_true(state.set_relation("scout", "lead", "allied"))
	assert_eq(state.relation("lead", "scout"), "distrust")
	assert_false(state.set_relation("scout", "scout", "allied"))
	assert_true(state.set_fact("supplies_lost", false))
	assert_false(state.fact("supplies_lost"))
	assert_true(state.has_fact("supplies_lost"))
	assert_false(state.has_fact("unknown"))
	for id: String in ["", "../outside", "Upper", "a".repeat(29)]:
		assert_false(state.set_fact(id, true))
		assert_false(state.record_choice("meeting_three", id))
		assert_false(state.observe(id, "bridge_open", "letter", "confirmed", 0))


func test_snapshot_roundtrip_copies_all_mutable_fields() -> void:
	var state := StoryCampaignState.new()
	assert_true(state.set_fact("bridge_open", false))
	assert_true(state.record_choice("meeting_one", "leave"))
	assert_true(state.set_relation("lead", "scout", "allied"))
	assert_true(state.observe("lead", "bridge_open", "report", "confirmed", 2))
	assert_true(state.observe("lead", "army_near", "messenger", "confirmed", 4))
	assert_true(state.observe("scout", "army_near", "letter", "testimony", 4))
	assert_eq(state.knowledge_of("lead"), PackedStringArray(["army_near", "bridge_open"]))
	var encoded := JSON.stringify(state.to_dict())
	var copy := StoryCampaignState.read(DataConvert.parse_json(encoded))
	assert_true(copy != null)
	if copy == null:
		return
	assert_eq(JSON.stringify(copy.to_dict()), encoded)
	assert_true(copy.set_relation("lead", "scout", "rival"))
	assert_true(copy.set_fact("bridge_open", true))
	assert_true(copy.observe("lead", "bridge_open", "visit", "confirmed", 6, false))
	var report := state.observation("lead", "bridge_open")
	report["claim"] = false
	var exported := state.to_dict()
	var knowledge: Dictionary = exported["knowledge"]
	var lead: Dictionary = knowledge["lead"]
	lead.clear()
	var flags := state.facts()
	flags["bridge_open"] = true
	var choices := state.choices()
	choices["meeting_one"] = "wait"
	assert_eq(JSON.stringify(state.to_dict()), encoded)
	assert_eq(state.observation("lead", "army_near").get("day"), 4)


func test_rejects_malformed_state_instead_of_silently_repairing_it() -> void:
	for raw: Variant in [null, [], {}, {"facts": {}, "choices": {}, "relations": {}}]:
		assert_true(StoryCampaignState.read(raw) == null)
	var base := StoryCampaignState.new().to_dict()
	for fields: Dictionary in [
		{"unknown": true},
		{"facts": {"bridge_open": "true"}},
		{"facts": {0: true}},
		{"choices": {"meeting_one": 1}},
		{"relations": {"lead": {}}},
		{"relations": {"lead": {"lead": "allied"}}},
		{"knowledge": {"lead": []}},
		{"knowledge": {"lead": {}}},
	]:
		var bad := base.duplicate(true)
		bad.merge(fields, true)
		assert_true(StoryCampaignState.read(bad) == null, JSON.stringify(fields))
	var complete := {"source": "letter", "grade": "confirmed", "day": 2, "claim": true}
	for fields: Dictionary in [
		{"source": "../letter"},
		{"grade": "guess"},
		{"day": -1},
		{"day": 3.25},
		{"day": "2"},
		{"day": NAN},
		{"day": StoryCampaignState.MAX_DAY + 1},
		{"claim": 1},
		{"unknown": true},
	]:
		var bad := base.duplicate(true)
		var report := complete.duplicate()
		report.merge(fields, true)
		bad["knowledge"] = {"lead": {"bridge_open": report}}
		assert_true(StoryCampaignState.read(bad) == null, str(fields))
