extends TestCase

const DRAFT := "res://tests/fixtures/story_event_rules/memory_events.json"
const Rules = preload("res://src/sim/story/story_event_rules.gd")


static func _catalog() -> StoryEventCatalog:
	return StoryEventCatalog.parse(FileAccess.get_file_as_string(DRAFT))


static func _reflect(actor: String) -> Rules.Context:
	return Rules.Context.new("reflection", actor, 8)


func test_authored_memory_is_personal_and_requires_actual_record() -> void:
	var catalog := _catalog()
	assert_eq(catalog.errors, PackedStringArray())
	var prior := StoryCampaignState.new()
	var player := Rules.resolve(
		catalog, prior, Rules.Context.new("observe", "player", 4), "player_record", "record"
	)
	assert_eq(player.status, Rules.Status.ACCEPTED)
	if player.candidate == null:
		return
	assert_true(player.candidate.remembers("player", "promise_seen"))
	assert_false(prior.remembers("player", "promise_seen"))
	assert_true(player.candidate.set_fact("pledged", true))
	assert_false(player.candidate.remembers("hero", "promise_seen"))
	assert_eq(Rules.available(catalog, player.candidate, _reflect("hero")), PackedStringArray())
	var rejected := Rules.resolve(
		catalog, player.candidate, _reflect("hero"), "recall", "acknowledge"
	)
	assert_eq(rejected.status, Rules.Status.EVENT_UNAVAILABLE)
	var hero := Rules.resolve(
		catalog, player.candidate, Rules.Context.new("sign", "hero", 8), "pledge", "accept"
	)
	assert_eq(hero.status, Rules.Status.ACCEPTED)
	if hero.candidate == null:
		return
	var restored := StoryCampaignState.read(
		DataConvert.parse_json(JSON.stringify(hero.candidate.to_dict()))
	)
	assert_true(restored != null)
	if restored == null:
		return
	assert_eq(
		restored.memory("hero", "promise_seen"),
		{
			"event": "pledge",
			"source": "witness",
			"day": 8,
			"tag": "promise",
			"context": "draft_meeting"
		}
	)
	assert_false(restored.remembers("other", "promise_seen"))
	assert_eq(Rules.available(catalog, restored, _reflect("other")), PackedStringArray())
	assert_eq(Rules.available(catalog, restored, _reflect("hero")), PackedStringArray(["recall"]))
	assert_eq(
		Rules.resolve(catalog, restored, _reflect("hero"), "recall", "acknowledge").status,
		Rules.Status.ACCEPTED
	)


func test_late_duplicate_immutable_memory_rolls_back_fact_and_receipt() -> void:
	var catalog := _catalog()
	var prior := StoryCampaignState.new()
	assert_true(
		prior.remember("hero", "promise_seen", "earlier", "old_witness", 1, "promise", "old")
	)
	var before := JSON.stringify(prior.to_dict())
	var result := Rules.resolve(
		catalog, prior, Rules.Context.new("replay", "hero", 8), "second_pledge", "overwrite"
	)
	assert_eq(result.status, Rules.Status.EFFECT_REJECTED)
	assert_true(result.candidate == null)
	assert_eq(JSON.stringify(prior.to_dict()), before)
	assert_false(prior.has_fact("second_written"))
	assert_eq(prior.choice_for("second_pledge"), "")
	assert_eq(prior.memory("hero", "promise_seen")["event"], "earlier")


static func _mutated_choice(mutation: Dictionary) -> StoryEventCatalog:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var events: Array = draft["events"]
	var event: Dictionary = events[0]
	var choices: Array = event["choices"]
	var choice: Dictionary = choices[0]
	var effects: Array = choice["effects"]
	var effect: Dictionary = effects[0]
	effect.merge(mutation, true)
	return StoryEventCatalog.parse(JSON.stringify(draft))


func test_authors_cannot_forge_memory_day_or_event_or_use_dangling_memory() -> void:
	for fields: Dictionary in [
		{"day": 99},
		{"event": "another"},
		{"actor": "unlisted"},
		{"memory": "unlisted"},
		{"source": true},
		{"tag": "victory"},
		{"context": "secret_location"}
	]:
		var catalog := _mutated_choice(fields)
		assert_false(catalog.errors.is_empty(), "bad memory descriptor: %s" % [fields])
		assert_true(catalog.event("player_record") == null)
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var declarations: Array = draft["memories"]
	declarations.append({"id": "promise_seen", "tag": "other", "context": "other"})
	var duplicate := StoryEventCatalog.parse(JSON.stringify(draft))
	assert_true("\n".join(duplicate.errors).contains("duplicate memory ID promise_seen"))
	declarations.pop_back()
	var rows: Array = draft["events"]
	var recall: Dictionary = rows[2]
	recall["requires"] = [{"remembers": "not_declared"}]
	assert_true(
		"\n".join(StoryEventCatalog.parse(JSON.stringify(draft)).errors).contains(
			"unknown memory not_declared"
		)
	)


func test_duplicate_memory_target_within_batch_is_rejected_at_authoring() -> void:
	var draft: Dictionary = DataConvert.parse_json(FileAccess.get_file_as_string(DRAFT))
	var rows: Array = draft["events"]
	var first: Dictionary = rows[0]
	var choices: Array = first["choices"]
	var choice: Dictionary = choices[0]
	var effects: Array = choice["effects"]
	var effect: Dictionary = effects[0]
	effects.append(effect.duplicate(true))
	var catalog := StoryEventCatalog.parse(JSON.stringify(draft))
	assert_true("\n".join(catalog.errors).contains("duplicate effect target"))
