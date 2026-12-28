extends TestCase

const DRAFT := "res://tests/fixtures/story_event_rules/scout_route.json"
const STATE := "res://tests/fixtures/story_event_rules/scout_state.json"
const Rules = preload("res://src/sim/story/story_event_rules.gd")


static func _catalog() -> StoryEventCatalog:
	return StoryEventCatalog.parse(FileAccess.get_file_as_string(DRAFT))


static func _state() -> StoryCampaignState:
	return StoryCampaignState.read(DataConvert.parse_json(FileAccess.get_file_as_string(STATE)))


static func _dawn(day: int, actor: String = "commander") -> Rules.Context:
	return Rules.Context.new("dawn", actor, day)


static func _report(day: int = 3, actor: String = "commander") -> Rules.Context:
	return Rules.Context.new("operation_report", actor, day)


func test_real_draft_uses_exact_inclusive_calendar_window_and_trigger() -> void:
	var catalog := _catalog()
	assert_eq(catalog.errors, PackedStringArray())
	var prior := _state()
	assert_true(prior != null)
	# Calendar offset 2 through 4 inclusive, on dawn only and for the acting character.
	assert_eq(Rules.available(catalog, prior, _dawn(1)), PackedStringArray())
	assert_eq(Rules.available(catalog, prior, _dawn(2)), PackedStringArray(["hear_bridge_report"]))
	assert_eq(Rules.available(catalog, prior, _dawn(4)), PackedStringArray(["hear_bridge_report"]))
	assert_eq(Rules.available(catalog, prior, _dawn(5)), PackedStringArray())
	assert_eq(Rules.available(catalog, prior, _dawn(3, "player")), PackedStringArray())
	assert_eq(Rules.choices(catalog, prior, _report(), "hear_bridge_report"), PackedStringArray())
	var refused := Rules.resolve(catalog, prior, _dawn(5), "hear_bridge_report", "read_report")
	assert_eq(refused.status, Rules.Status.EVENT_UNAVAILABLE)
	assert_true(refused.candidate == null)


func test_unset_is_not_authoritative_false_but_explicit_false_opens_event() -> void:
	var catalog := _catalog()
	var prior := StoryCampaignState.new()
	assert_eq(Rules.available(catalog, prior, _dawn(2)), PackedStringArray())
	assert_true(prior.set_fact("road_blocked", true))
	assert_eq(Rules.available(catalog, prior, _dawn(2)), PackedStringArray())
	assert_true(prior.set_fact("road_blocked", false))
	assert_eq(Rules.available(catalog, prior, _dawn(2)), PackedStringArray(["hear_bridge_report"]))


func test_actor_cannot_use_player_knowledge_world_truth_or_rumor() -> void:
	var catalog := _catalog()
	var prior := _state()
	assert_true(prior.knows("player", "bridge_safe"))
	assert_false(prior.knows("commander", "bridge_safe"))
	assert_true(prior.set_fact("bridge_safe", true))
	assert_true(prior.observe("commander", "bridge_safe", "rumor", "rumor", 1, true))
	assert_eq(Rules.choices(catalog, prior, _report(), "choose_route"), PackedStringArray())
	var refused := Rules.resolve(catalog, prior, _report(), "choose_route", "wait")
	assert_eq(refused.status, Rules.Status.EVENT_UNAVAILABLE)
	assert_true(refused.candidate == null)
	var reveal := Rules.resolve(catalog, prior, _dawn(2), "hear_bridge_report", "read_report")
	assert_eq(reveal.status, Rules.Status.ACCEPTED)
	assert_false(prior.knows("commander", "bridge_safe"), "draft choice never mutates live state")
	assert_true(reveal.candidate.knows("commander", "bridge_safe"))
	assert_false(reveal.candidate.knows("courier", "bridge_safe"))
	assert_eq(
		Rules.choices(catalog, reveal.candidate, _report(), "choose_route"),
		PackedStringArray(["cross", "wait"])
	)
	assert_eq(
		Rules.choices(catalog, reveal.candidate, _report(3, "player"), "choose_route"),
		PackedStringArray()
	)


func test_choice_is_rechecked_and_receipt_survives_serialization() -> void:
	var catalog := _catalog()
	var prior := _state()
	var reveal := Rules.resolve(catalog, prior, _dawn(2), "hear_bridge_report", "read_report")
	assert_eq(reveal.status, Rules.Status.ACCEPTED)
	assert_false(reveal.candidate.has_fact("bridge_safe"), "observation is not a world fact")
	var reopened := StoryCampaignState.read(
		DataConvert.parse_json(JSON.stringify(reveal.candidate.to_dict()))
	)
	assert_eq(reopened.choice_for("hear_bridge_report"), "read_report")
	assert_eq(Rules.available(catalog, reopened, _dawn(3)), PackedStringArray())
	var repeat := Rules.resolve(catalog, reopened, _dawn(3), "hear_bridge_report", "shelve_report")
	assert_eq(repeat.status, Rules.Status.EVENT_UNAVAILABLE)
	var old_menu := Rules.choices(catalog, reopened, _report(), "choose_route")
	assert_true("cross" in old_menu)
	assert_true(reopened.observe("commander", "ford_open", "road_check", "confirmed", 3, false))
	var changed := Rules.resolve(catalog, reopened, _report(), "choose_route", "cross")
	assert_eq(changed.status, Rules.Status.CHOICE_UNAVAILABLE)
	assert_true(changed.candidate == null)
	assert_false(reopened.has_fact("crossed"))
	assert_eq(reopened.choice_for("choose_route"), "")
	var accepted := Rules.resolve(catalog, reopened, _report(), "choose_route", "wait")
	assert_eq(accepted.status, Rules.Status.ACCEPTED)
	assert_true(accepted.candidate.fact("stayed"))
	assert_false(accepted.candidate.has_fact("crossed"))
	assert_eq(accepted.candidate.choice_for("choose_route"), "wait")
	assert_false(reopened.has_fact("stayed"))


func test_event_effects_are_atomic_if_a_report_is_rejected() -> void:
	var catalog := _catalog()
	var prior := _state()
	assert_true(prior.observe("commander", "bridge_safe", "scout", "confirmed", 2, true))
	assert_true(prior.observe("courier", "crossed", "late_report", "rumor", 7, false))
	var before := JSON.stringify(prior.to_dict())
	var failed := Rules.resolve(catalog, prior, _report(), "choose_route", "cross")
	assert_eq(failed.status, Rules.Status.EFFECT_REJECTED)
	assert_true(failed.candidate == null)
	assert_eq(JSON.stringify(prior.to_dict()), before, "reject fact, relation, report and receipt")
	var later := Rules.resolve(catalog, prior, _report(7), "choose_route", "cross")
	assert_eq(later.status, Rules.Status.ACCEPTED)
	assert_true(later.candidate.fact("crossed"))
	assert_eq(later.candidate.relation("commander", "guild"), "trusted")
	assert_true(later.candidate.knows("courier", "crossed"))
	assert_eq(later.candidate.observation("courier", "crossed")["source"], "march_record")
	assert_eq(later.candidate.choice_for("choose_route"), "cross")
	assert_eq(JSON.stringify(prior.to_dict()), before)


static func _broken_draft(key: String, value: Variant) -> StoryEventCatalog:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var rows: Array = draft["events"]
	var first: Dictionary = rows[0]
	first[key] = value
	return StoryEventCatalog.parse(JSON.stringify(draft))


func test_catalog_diagnostics_fail_closed_on_invalid_draft_fields() -> void:
	var cases: Array[Array] = [
		["actor", "ghost", "unknown ID ghost"],
		["from_day", 2.5, "whole non-negative"],
		["through_day", 1, "from_day must not be later"],
		["requires", [{"fact": "road_blocked", "is": "false"}], "expected a boolean"],
		["requires", [{"knows": "bridge_safe", "actor": "player"}], "unknown field"],
		["requires", [{"knows": "unlisted"}], "unknown ID unlisted"],
		["choices", [], "expected at least one choice"],
		[
			"choices",
			[{"id": "go", "effects": []}, {"id": "go", "effects": []}],
			"duplicate choice ID go"
		],
		["choices", [{"id": "go", "effects": [{"kind": "award_gold"}]}], "unknown effect kind"],
		["script", "some_method", "unknown field"],
	]
	for item in cases:
		var field: String = item[0]
		var broken := _broken_draft(field, item[1])
		var expected: String = item[2]
		assert_true(
			"\n".join(broken.errors).contains(expected),
			"%s must give a useful validation error: %s" % [field, broken.errors]
		)
		assert_eq(Rules.available(broken, _state(), _dawn(2)), PackedStringArray())
		var refused := Rules.resolve(
			broken, _state(), _dawn(2), "hear_bridge_report", "read_report"
		)
		assert_eq(refused.status, Rules.Status.INVALID_CONTEXT)
		assert_true(refused.candidate == null)


func test_duplicate_effect_target_and_wrong_observation_grade_fail_closed() -> void:
	var first := {"kind": "set_fact", "fact": "crossed", "value": true}
	var second := {"kind": "set_fact", "fact": "crossed", "value": false}
	var third := {
		"kind": "observe",
		"fact": "crossed",
		"actor": "scout",
		"source": "sight",
		"grade": "gossip",
		"claim": true
	}
	var broken := _broken_draft("choices", [{"id": "go", "effects": [first, second, third]}])
	assert_true("\n".join(broken.errors).contains("duplicate effect target"))
	assert_true("\n".join(broken.errors).contains("unknown observation grade gossip"))
	assert_true(broken.event("hear_bridge_report") == null)


func test_draft_order_and_duplicate_ids_do_not_depend_on_dictionary_hashes() -> void:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var rows: Array = draft["events"]
	var first: Dictionary = rows[0]
	var extra := first.duplicate(true)
	extra["id"] = "another_dawn"
	rows.insert(0, extra)
	var catalog := StoryEventCatalog.parse(JSON.stringify(draft))
	assert_eq(
		Rules.available(catalog, _state(), _dawn(3)),
		PackedStringArray(["another_dawn", "hear_bridge_report"])
	)
	rows.append(first)
	var duplicate := StoryEventCatalog.parse(JSON.stringify(draft))
	assert_true("\n".join(duplicate.errors).contains("duplicate event ID hear_bridge_report"))
	assert_eq(Rules.available(duplicate, _state(), _dawn(3)), PackedStringArray())


func test_directional_relation_unlocks_only_the_owner_after_reload() -> void:
	var catalog := _catalog()
	var prior := _state()
	assert_true(prior.observe("commander", "bridge_safe", "scout", "confirmed", 2, true))
	assert_true(prior.set_relation("guild", "commander", "trusted"))
	var council := Rules.Context.new("council", "commander", 4)
	assert_eq(Rules.available(catalog, prior, council), PackedStringArray())
	var crossed := Rules.resolve(catalog, prior, _report(), "choose_route", "cross")
	assert_eq(crossed.status, Rules.Status.ACCEPTED)
	assert_eq(prior.relation("commander", "guild"), "")
	var restored := StoryCampaignState.read(
		DataConvert.parse_json(JSON.stringify(crossed.candidate.to_dict()))
	)
	assert_eq(restored.relation("commander", "guild"), "trusted")
	assert_eq(Rules.available(catalog, restored, council), PackedStringArray(["treat_with_guild"]))
	var audience := Rules.resolve(catalog, restored, council, "treat_with_guild", "pledge")
	assert_eq(audience.status, Rules.Status.ACCEPTED)
	assert_eq(audience.candidate.relation("commander", "guild"), "pledged")
	assert_eq(audience.candidate.relation("guild", "commander"), "trusted")
	assert_eq(audience.candidate.choice_for("treat_with_guild"), "pledge")
	assert_eq(restored.relation("commander", "guild"), "trusted")


func test_unknown_and_self_relations_are_author_errors() -> void:
	var cases: Array[Array] = [
		[[{"relation": "ghost", "is": "trusted"}], "unknown ID ghost"],
		[[{"relation": "guild", "is": "friendish"}], "unknown ID friendish"],
		[[{"relation": "commander", "is": "trusted"}], "relation target must differ"],
		[[{"relation": "guild", "is": "trusted", "actor": "player"}], "unknown field"],
	]
	for item in cases:
		var draft := _broken_draft("requires", item[0])
		var expected: String = item[1]
		assert_true("\n".join(draft.errors).contains(expected))
	var mutation := {
		"kind": "set_relation", "actor": "guild", "target": "guild", "value": "friendish"
	}
	var broken := _broken_draft("choices", [{"id": "go", "effects": [mutation]}])
	var errors := "\n".join(broken.errors)
	assert_true(errors.contains("relation target must differ"))
	assert_true(errors.contains("unknown ID friendish"))


func test_priority_and_attention_annotate_without_confirming_or_suppressing_offers() -> void:
	var catalog := _catalog()
	var prior := _state()
	var context := Rules.Context.new("camp_review", "commander", 3)
	var expected := PackedStringArray(["water_stop", "brief_roads", "watch_report", "campfire"])
	assert_eq(Rules.available(catalog, prior, context), expected)
	var offers := Rules.offers(catalog, prior, context)
	if offers.size() != expected.size():
		fail("Expected four available categories, without the undisclosed mandatory order.")
		return
	assert_eq(offers[0].category, StoryEventCatalog.Category.CONDITIONAL)
	assert_false(offers[0].requires_attention)
	assert_eq(offers[1].category, StoryEventCatalog.Category.MANDATORY)
	assert_true(offers[1].requires_attention)
	assert_eq(offers[1].choices, PackedStringArray(["review"]))
	assert_eq(offers[2].category, StoryEventCatalog.Category.DYNAMIC)
	assert_eq(offers[3].category, StoryEventCatalog.Category.ATMOSPHERIC)
	assert_eq(offers[0].priority, 100)
	assert_eq(offers[1].priority, 80)
	assert_eq(offers[2].priority, 80)
	assert_true(prior.choices().is_empty(), "watching the list never chooses a mandatory option")
	assert_eq(
		Rules.resolve(catalog, prior, context, "sealed_order", "open").status,
		Rules.Status.CHOICE_UNAVAILABLE
	)
	# A visible mandatory offer is not a gate on an unrelated action.
	var pause := Rules.resolve(catalog, prior, context, "water_stop", "pause")
	assert_eq(pause.status, Rules.Status.ACCEPTED)
	assert_eq(pause.candidate.choice_for("brief_roads"), "")
	assert_eq(Rules.available(catalog, pause.candidate, context), expected.slice(1))
	# A mandatory event still honours knowledge and calendar bounds.
	assert_true(prior.observe("commander", "bridge_safe", "report", "confirmed", 3, true))
	assert_eq(Rules.available(catalog, prior, context)[0], "sealed_order")
	assert_eq(
		Rules.available(catalog, prior, Rules.Context.new("camp_review", "commander", 4)),
		PackedStringArray()
	)


func test_positive_priority_collision_keeps_id_order_when_author_rows_are_reversed() -> void:
	var raw: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var rows: Array = raw["events"]
	rows.reverse()
	var reversed := StoryEventCatalog.parse(JSON.stringify(raw))
	var prior := _state()
	var context := Rules.Context.new("camp_review", "commander", 3)
	var order := Rules.available(reversed, prior, context)
	assert_eq(order, PackedStringArray(["water_stop", "brief_roads", "watch_report", "campfire"]))
	assert_eq(order, Rules.available(_catalog(), prior, context))
	var legacy := _catalog().event("hear_bridge_report")
	assert_eq(legacy.priority, 0)
	assert_eq(legacy.category, StoryEventCatalog.Category.CONDITIONAL)
	assert_false(Rules.offers(_catalog(), prior, _dawn(2))[0].requires_attention)


func test_invalid_event_priority_and_category_fail_closed() -> void:
	for invalid: Variant in [-1, 101, 80.5, "90", true]:
		var draft := _broken_draft("priority", invalid)
		assert_true("\n".join(draft.errors).contains("story_events.events[0].priority"))
		assert_eq(Rules.available(draft, _state(), _dawn(2)), PackedStringArray())
	var category := _broken_draft("category", "critical")
	assert_true("\n".join(category.errors).contains("unknown event category critical"))


static func _requirement_draft(event_terms: Array, choices: Array) -> StoryEventCatalog:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var rows: Array = draft["events"]
	var first: Dictionary = rows[0]
	first["requires"] = event_terms
	first["choices"] = choices
	return StoryEventCatalog.parse(JSON.stringify(draft))


func test_catalog_rejects_provably_conflicting_conjunctions_at_exact_path() -> void:
	var cases: Array[Array] = [
		[
			{"fact": "road_blocked", "is": false},
			{"fact": "road_blocked", "is": true},
			"contradictory fact road_blocked",
		],
		[
			{"relation": "guild", "is": "trusted"},
			{"relation": "guild", "is": "pledged"},
			"contradictory relation guild",
		],
	]
	var prefix := "story_events.events[0]"
	for terms in cases:
		var path: String = terms[2]
		var first: Dictionary = terms[0]
		var second: Dictionary = terms[1]
		var empty := {"id": "other", "effects": []}
		var event_conflict := _requirement_draft([first, second], [empty])
		var option_conflict := _requirement_draft(
			[], [empty, {"id": "go", "requires": [first, second], "effects": []}]
		)
		var inherited := _requirement_draft(
			[first], [empty, {"id": "go", "requires": [second], "effects": []}]
		)
		assert_true("\n".join(event_conflict.errors).contains(prefix + ".requires[1]: " + path))
		assert_true(
			"\n".join(option_conflict.errors).contains(prefix + ".choices[1].requires[1]: " + path)
		)
		assert_true(
			"\n".join(inherited.errors).contains(prefix + ".choices[1].requires[0]: " + path)
		)
		for invalid: StoryEventCatalog in [event_conflict, option_conflict, inherited]:
			assert_true(invalid.event("hear_bridge_report") == null)
			assert_eq(Rules.available(invalid, _state(), _dawn(3)), PackedStringArray())


func test_independent_requirements_and_mutually_exclusive_options_remain_valid() -> void:
	var false_fact := {"fact": "road_blocked", "is": false}
	var testimony := {"knows": "road_blocked"}
	var trusted := {"relation": "guild", "is": "trusted"}
	var pledged := {"relation": "guild", "is": "pledged"}
	var catalog := _requirement_draft(
		[false_fact, testimony, false_fact],
		[
			{"id": "go", "requires": [false_fact, trusted, trusted], "effects": []},
			{"id": "stay", "requires": [pledged], "effects": []},
		]
	)
	assert_eq(catalog.errors, PackedStringArray())
	var prior := StoryCampaignState.new()
	assert_true(prior.set_fact("road_blocked", false))
	assert_true(prior.observe("commander", "road_blocked", "dispatch", "confirmed", 3, true))
	assert_true(prior.set_relation("commander", "guild", "trusted"))
	assert_eq(
		Rules.choices(catalog, prior, _dawn(3), "hear_bridge_report"), PackedStringArray(["go"])
	)
	assert_true(prior.set_relation("commander", "guild", "pledged"))
	assert_eq(
		Rules.choices(catalog, prior, _dawn(3), "hear_bridge_report"), PackedStringArray(["stay"])
	)
	# Opposite facts in separate alternatives are valid, not a contradiction.
	var branches := _requirement_draft(
		[],
		[
			{"id": "go", "requires": [false_fact], "effects": []},
			{"id": "stay", "requires": [{"fact": "road_blocked", "is": true}], "effects": []},
		]
	)
	assert_eq(branches.errors, PackedStringArray())
	assert_eq(
		Rules.choices(branches, prior, _dawn(3), "hear_bridge_report"), PackedStringArray(["go"])
	)
	assert_true(prior.set_fact("road_blocked", true))
	assert_eq(
		Rules.choices(branches, prior, _dawn(3), "hear_bridge_report"), PackedStringArray(["stay"])
	)
