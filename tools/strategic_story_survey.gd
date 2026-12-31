extends SceneTree
## Exhaust every authored narrative answer over the two current routes and both battle
## verdicts. This is a story projection survey, not a fabricated native battle receipt.
## godot --headless --path . -s res://tools/strategic_story_survey.gd

const TRANSLATIONS := "res://data/i18n/ru.po"

var _book := StoryEventChapter.load_default()
var _seen: Dictionary[String, bool] = {}
var _options: Dictionary[String, bool] = {}
var _failures: PackedStringArray = []
var _endings := 0
var _decisions := 0


func _initialize() -> void:
	if not _book.errors.is_empty():
		print("STORY validation: ", _book.errors)
		quit(1)
		return
	for bypass: bool in [false, true]:
		var river_verdicts := (
			PackedStringArray(["held", "lost"]) if not bypass else PackedStringArray([""])
		)
		for river: String in river_verdicts:
			for quarry: String in ["held", "lost"]:
				_walk(bypass, river, quarry)
	_verify_coverage()
	_verify_translations()
	print(
		(
			"STORY scenes=%d choices=%d terminal_paths=%d decisions=%d errors=%d"
			% [_seen.size(), _options.size(), _endings, _decisions, _failures.size()]
		)
	)
	for failure: String in _failures:
		print(failure)
	quit(0 if _failures.is_empty() else 1)


func _walk(bypass: bool, river: String, quarry: String) -> void:
	var states: Array[StoryCampaignState] = [StoryCampaignState.new()]
	states = _at(states, 1, "west_fork", false, false)
	if bypass:
		states = _at(states, 1, "river_mill", false, false)
	else:
		_set_observed(states, "river_watch_" + river)
		states = _at(states, 2, "river_post", river == "lost", false)
	# On the bypass the player still experiences a new dawn after the quarry battle.
	_set_observed(states, "quarry_stand_" + quarry)
	states = _at(states, 3, "quarry_post", river == "lost", quarry == "lost")
	states = _at(states, 4, "reinhard_lands", river == "lost", quarry == "lost")
	for state: StoryCampaignState in states:
		var open := state.relation("ferdinand", "reinhard") == "openness"
		var final := state.choice_for("reinhard_open" if open else "reinhard_reserved")
		if final != "continue" or state.choice_for("reinhard_council").is_empty():
			_failures.append("route ended without the visible consequence of the final choice")
		else:
			_endings += 1


func _set_observed(states: Array[StoryCampaignState], fact: String) -> void:
	for state: StoryCampaignState in states:
		if not state.set_fact(fact, true):
			_failures.append("invalid fixture fact " + fact)


func _at(
	states: Array[StoryCampaignState], day: int, node: String, river_lost: bool, quarry_lost: bool
) -> Array[StoryCampaignState]:
	var complete: Array[StoryCampaignState] = []
	var queue := states.duplicate()
	while not queue.is_empty():
		var current: StoryCampaignState = queue.pop_back()
		var offered := _book.offers(current, day, node, river_lost, quarry_lost)
		if offered.is_empty():
			complete.append(current)
			continue
		var next := offered[0]
		_seen[next.id] = true
		for option: String in next.choices:
			var before := JSON.stringify(current.to_dict())
			var candidate := _book.resolve(
				current, day, node, river_lost, quarry_lost, next.id, option
			)
			if (
				candidate == null
				or candidate.choice_for(next.id) != option
				or JSON.stringify(current.to_dict()) != before
				or candidate.choices().size() != current.choices().size() + 1
			):
				_failures.append(
					"refused, replayed or mutated prior state: %s/%s" % [next.id, option]
				)
				continue
			_verify_effects(current, candidate, next.id, option)
			_options[next.id + "/" + option] = true
			_decisions += 1
			queue.append(candidate)
	return complete


func _verify_coverage() -> void:
	var data: Dictionary = DataConvert.parse_json(
		FileAccess.get_file_as_string(StoryEventChapter.PATH)
	)
	for row: Dictionary in data["events"]:
		var id := str(row["id"])
		if not _seen.has(id):
			_failures.append("unreachable scene " + id)
		for answer: Dictionary in row["choices"]:
			if not _options.has(id + "/" + str(answer["id"])):
				_failures.append("unreachable answer %s/%s" % [id, answer["id"]])


func _verify_translations() -> void:
	var russian := FileAccess.get_file_as_string(TRANSLATIONS)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--translations="):
			# Allows the owner's staging translation fragment before the shared ru.po is merged.
			russian = FileAccess.get_file_as_string(arg.trim_prefix("--translations="))
	for key: String in _book.english:
		var marker := 'msgid "%s"\nmsgstr "' % key
		var at := russian.find(marker)
		if at < 0 or russian.substr(at + marker.length(), 1) == '"':
			_failures.append("missing Russian text: " + key)


func _verify_effects(
	before: StoryCampaignState, after: StoryCampaignState, event_id: String, option: String
) -> void:
	var entry := _book.catalog.event(event_id)
	var choice := entry.choices[option]
	var changed := false
	for effect: StoryEventCatalog.Effect in choice.effects:
		if effect.kind == StoryEventCatalog.Mutation.SET_RELATION:
			var current := after.relation(effect.actor, effect.target)
			if (
				current != effect.relation
				or before.relation(effect.actor, effect.target) == current
			):
				_failures.append(
					"relationship effect not actually changed: %s/%s" % [event_id, option]
				)
			else:
				changed = true
		elif effect.kind == StoryEventCatalog.Mutation.SET_FACT:
			if not after.has_fact(effect.fact) or after.fact(effect.fact) != effect.value:
				_failures.append("fact effect missing: %s/%s" % [event_id, option])
	# Every actual multi-answer decision affects a persisted directional relationship.
	# The one-answer follow-ups instead acknowledge or reveal the consequence.
	if entry.choices.size() > 1 and event_id != "road_letter" and not changed:
		_failures.append("no relationship consequence: %s/%s" % [event_id, option])
