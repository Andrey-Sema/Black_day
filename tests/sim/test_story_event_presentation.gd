extends TestCase

const FIXTURE := "res://tests/fixtures/story_event_rules/presentation.json"
const Rules = preload("res://src/sim/story/story_event_rules.gd")


static func _draft() -> Dictionary:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(FIXTURE))
	return draft


static func _raw_events(draft: Dictionary) -> Array:
	var rows: Array = draft["events"]
	return rows


static func _catalog(draft: Dictionary) -> StoryEventCatalog:
	return StoryEventCatalog.parse(JSON.stringify(draft))


func test_presentation_only_exposes_eligible_events_and_option_keys() -> void:
	var catalog := _catalog(_draft())
	assert_eq(catalog.errors, PackedStringArray())
	var context := Rules.Context.new("meeting", "hero", 3)
	var state := StoryCampaignState.new()
	assert_true(state.observe("player", "sealed_report", "private_view", "confirmed", 1))
	assert_true(state.set_fact("sealed_report", true))
	var offers := Rules.offers(catalog, state, context)
	assert_eq(Rules.available(catalog, state, context), PackedStringArray(["briefing", "legacy"]))
	if offers.size() != 2:
		fail("Only the visible briefing and legacy event are projected.")
		return
	assert_eq(offers[0].title_key, "story.sample.title")
	assert_eq(offers[0].body_key, "story.sample.body")
	assert_eq(offers[0].choice_labels, {"listen": "story.common.listen"})
	assert_eq(offers[0].choices, PackedStringArray(["listen"]))
	assert_eq(offers[1].title_key, "")
	assert_eq(offers[1].body_key, "")
	assert_true(offers[1].choice_labels.is_empty())
	offers[0].choice_labels["listen"] = "changed"
	assert_eq(
		Rules.offers(catalog, state, context)[0].choice_labels,
		{"listen": "story.common.listen"},
		"caller projection cannot change authored labels"
	)
	assert_true(state.observe("hero", "sealed_report", "disclosed", "confirmed", 3))
	var revealed := Rules.offers(catalog, state, context)
	assert_eq(
		Rules.available(catalog, state, context),
		PackedStringArray(["briefing", "hidden_briefing", "legacy"])
	)
	assert_eq(
		revealed[0].choice_labels,
		{"listen": "story.common.listen", "private": "story.sample.private_option"}
	)
	assert_eq(revealed[1].title_key, "story.hidden.title")
	var other := Rules.offers(catalog, state, Rules.Context.new("meeting", "other", 3))
	assert_eq(other.size(), 1)
	assert_eq(other[0].title_key, "story.other.title")


func test_localization_registry_rejects_duplicate_malformed_and_unlisted_keys() -> void:
	for bad: Variant in ["story..bad", "story.BAD", "a", 4, "story bad.x"]:
		var draft := _draft()
		var keys: Array = draft["localization_keys"]
		keys.append(bad)
		assert_true("\n".join(_catalog(draft).errors).contains("dot-separated localization key"))
	var duplicate := _draft()
	var keys: Array = duplicate["localization_keys"]
	keys.append("story.sample.title")
	assert_true("\n".join(_catalog(duplicate).errors).contains("duplicate localization key"))
	keys.pop_back()
	keys.erase("story.sample.private_option")
	var dangling := _catalog(duplicate)
	assert_true(
		"\n".join(dangling.errors).contains("unknown localization key story.sample.private_option")
	)
	assert_true(dangling.event("briefing") == null)


func test_partial_or_duplicate_presentation_is_not_a_valid_catalog() -> void:
	var draft := _draft()
	var events := _raw_events(draft)
	var event: Dictionary = events[0]
	var choices: Array = event["choices"]
	var private: Dictionary = choices[1]
	var listen: Dictionary = choices[0]
	private.erase("label_key")
	assert_true("\n".join(_catalog(draft).errors).contains("required for event presentation"))
	private["label_key"] = listen["label_key"]
	assert_true("\n".join(_catalog(draft).errors).contains("duplicate presentation key"))
	private["label_key"] = "story.sample.private_option"
	event["presentation"] = {"title_key": "story.sample.title"}
	assert_true("\n".join(_catalog(draft).errors).contains("missing field"))
	event["presentation"] = null
	assert_true("\n".join(_catalog(draft).errors).contains("label_key requires event presentation"))


func test_inline_text_is_not_presentation_and_legacy_catalog_is_unchanged() -> void:
	var draft := _draft()
	var event: Dictionary = _raw_events(draft)[0]
	event["presentation"] = {"title": "Inline title", "body": "inline body"}
	assert_true("\n".join(_catalog(draft).errors).contains("unknown field"))
	var legacy := StoryEventCatalog.parse(
		FileAccess.get_file_as_string("res://tests/fixtures/story_event_rules/scout_route.json")
	)
	assert_true(legacy.errors.is_empty())
	var state := StoryCampaignState.read(
		DataConvert.parse_json(
			FileAccess.get_file_as_string("res://tests/fixtures/story_event_rules/scout_state.json")
		)
	)
	var offers := Rules.offers(legacy, state, Rules.Context.new("dawn", "commander", 2))
	assert_eq(offers.size(), 1)
	assert_true(offers[0].choice_labels.is_empty())
	assert_eq(offers[0].title_key, "")
