extends SceneTree
## Deterministic author-data stress, not a campaign, tactical benchmark or device FPS test.

const Rules = preload("res://src/sim/story/story_event_rules.gd")
const GROUPS := 100
const DAY := 5

var _queries: PackedInt64Array = []
var _accepted: PackedInt64Array = []
var _refused: PackedInt64Array = []
var _snapshots: PackedInt64Array = []
var _checks: int


func _initialize() -> void:
	quit(0 if _run() else 1)


func _run() -> bool:
	var raw := _draft()
	var text := JSON.stringify(raw)
	var started := Time.get_ticks_usec()
	var catalog := StoryEventCatalog.parse(text)
	var parse_us := Time.get_ticks_usec() - started
	if not _ok(catalog.errors.is_empty(), "valid generated catalog"):
		return false
	if not _invalid_catalogs(raw) or not _invalid_values():
		return false
	var state := _start_state()
	var hero := Rules.Context.new("arrival", "hero", DAY)
	var player := Rules.Context.new("arrival", "player", DAY)
	var other := Rules.Context.new("arrival", "other", DAY)
	if state == null or not _verify_order(raw, catalog, state, player):
		return false
	for index in GROUPS:
		state = _group(catalog, state, index, hero, other)
		if state == null:
			return false
	if not _ok(state.choices().size() == GROUPS * 3, "one receipt per accepted choice"):
		return false
	print(
		(
			"STORY_EVENT_STRESS "
			+ JSON.stringify(
				{
					"events": GROUPS * 8,
					"bytes": text.to_utf8_buffer().size(),
					"checks": _checks,
					"parse_us": parse_us,
					"query_us": _statistics(_queries),
					"accept_us": _statistics(_accepted),
					"refuse_us": _statistics(_refused),
					"snapshot_us": _statistics(_snapshots),
					"state_sha256": JSON.stringify(state.to_dict()).sha256_text()
				}
			)
		)
	)
	return true


func _group(
	catalog: StoryEventCatalog,
	state: StoryCampaignState,
	index: int,
	hero: Rules.Context,
	other: Rules.Context
) -> StoryCampaignState:
	var report := Rules.Context.new("reveal", "hero", DAY)
	var council := Rules.Context.new("council", "hero", DAY)
	var route_id := _id("route", index)
	var report_id := _id("report", index)
	var treat_id := _id("treat", index)
	if (
		not _ok(_available(catalog, state, hero).is_empty(), "no hero knowledge before report")
		or not _reject(catalog, state, hero, route_id, "go", Rules.Status.EVENT_UNAVAILABLE)
	):
		return null
	var next := _accept(catalog, state, report, report_id)
	if (
		next == null
		or not _reject(catalog, next, report, report_id, "go", Rules.Status.EVENT_UNAVAILABLE)
	):
		return null
	if (
		not _ok(
			_available(catalog, next, hero) == PackedStringArray([route_id]), "exact hero offer"
		)
		or not _ok(_available(catalog, next, other).is_empty(), "other actor does not see clue")
		or not _reject(
			catalog, next, other, _id("other", index), "go", Rules.Status.EVENT_UNAVAILABLE
		)
		or not _reject(catalog, next, hero, route_id, "missing", Rules.Status.CHOICE_UNAVAILABLE)
	):
		return null
	next = _accept(catalog, next, hero, route_id)
	if (
		next == null
		or not _reject(catalog, next, hero, route_id, "go", Rules.Status.EVENT_UNAVAILABLE)
		or not _ok(
			_available(catalog, next, council) == PackedStringArray([treat_id]),
			"directional consequence"
		)
	):
		return null
	next = _accept(catalog, next, council, treat_id)
	if (
		next == null
		or not _reject(catalog, next, council, treat_id, "go", Rules.Status.EVENT_UNAVAILABLE)
	):
		return null
	return _round_trip(next, index)


func _start_state() -> StoryCampaignState:
	var state := StoryCampaignState.new()
	if not state.set_fact("ready", true):
		return null
	for index in GROUPS:
		var clue := _id("clue", index)
		if (
			not state.set_fact(clue, index % 2 == 0)
			or not state.observe("player", clue, "player_view", "confirmed", 0)
		):
			return null
	return state


static func _draft() -> Dictionary:
	var rows: Array[Dictionary] = []
	var facts: Array[String] = ["ready"]
	var actors: Array[String] = ["hero", "player", "other"]
	for index in GROUPS:
		var clue := _id("clue", index)
		var guild := _id("guild", index)
		facts.append_array([clue, _id("taken", index), _id("unset", index)])
		actors.append(guild)
		rows.append_array(_rows(index, clue, guild))
	return {
		"version": 1,
		"actors": actors,
		"facts": facts,
		"relation_states": ["trusted", "pledged"],
		"events": rows
	}


static func _rows(index: int, clue: String, guild: String) -> Array[Dictionary]:
	var asks: Array[Dictionary] = [{"knows": clue}]
	var route_effects: Array[Dictionary] = [
		{"kind": "set_fact", "fact": _id("taken", index), "value": true},
		{"kind": "set_relation", "actor": "hero", "target": guild, "value": "trusted"}
	]
	var observation: Array[Dictionary] = [
		{
			"kind": "observe",
			"fact": clue,
			"actor": "hero",
			"source": "draft_report",
			"grade": "confirmed",
			"claim": true
		}
	]
	return [
		_row("report", index, "reveal", "hero", [], observation),
		_row("route", index, "arrival", "hero", asks, route_effects),
		_row("other", index, "arrival", "other", asks),
		_row("player", index, "arrival", "player", asks),
		_row("expired", index, "arrival", "hero", [], [], 0, 1),
		_row("future", index, "arrival", "hero", [], [], DAY + 1),
		_row(
			"treat",
			index,
			"council",
			"hero",
			[{"relation": guild, "is": "trusted"}],
			[{"kind": "set_relation", "actor": "hero", "target": guild, "value": "pledged"}]
		),
		_row("blocked", index, "arrival", "hero", [{"fact": _id("unset", index), "is": false}])
	]


static func _row(
	prefix: String,
	index: int,
	trigger: String,
	actor: String,
	requires: Array[Dictionary],
	effects: Array[Dictionary] = [],
	from_day: int = 0,
	through_day: int = StoryCampaignState.MAX_DAY
) -> Dictionary:
	var categories := ["mandatory", "conditional", "dynamic", "atmospheric"]
	return {
		"id": _id(prefix, index),
		"actor": actor,
		"trigger": trigger,
		"category": categories[index % categories.size()],
		"priority": index % 10 + 1,
		"from_day": from_day,
		"through_day": through_day,
		"requires": requires,
		"choices": [{"id": "go", "effects": effects}]
	}


static func _id(prefix: String, index: int) -> String:
	return "%s_%03d" % [prefix, index]


func _verify_order(
	raw: Dictionary, catalog: StoryEventCatalog, state: StoryCampaignState, context: Rules.Context
) -> bool:
	var rows: Array = raw["events"]
	rows.reverse()
	var reversed := StoryEventCatalog.parse(JSON.stringify(raw))
	rows.reverse()
	var expected: PackedStringArray = []
	for digit in range(9, -1, -1):
		for index in range(digit, GROUPS, 10):
			expected.append(_id("player", index))
	return (
		_ok(reversed.errors.is_empty(), "reversed catalog remains valid")
		and _ok(_available(catalog, state, context) == expected, "analytic priority order")
		and _ok(_available(reversed, state, context) == expected, "same order reversed input")
	)


func _available(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Rules.Context
) -> PackedStringArray:
	var started := Time.get_ticks_usec()
	var result := Rules.available(catalog, state, context)
	_queries.append(Time.get_ticks_usec() - started)
	return result


func _accept(
	catalog: StoryEventCatalog, state: StoryCampaignState, context: Rules.Context, id: String
) -> StoryCampaignState:
	var before := JSON.stringify(state.to_dict())
	var started := Time.get_ticks_usec()
	var result := Rules.resolve(catalog, state, context, id, "go")
	_accepted.append(Time.get_ticks_usec() - started)
	if not _ok(
		(
			result.status == Rules.Status.ACCEPTED
			and result.candidate != null
			and JSON.stringify(state.to_dict()) == before
		),
		"accept and preserve prior state: " + id
	):
		return null
	return result.candidate


func _reject(
	catalog: StoryEventCatalog,
	state: StoryCampaignState,
	context: Rules.Context,
	id: String,
	choice: String,
	expected: Rules.Status
) -> bool:
	var before := JSON.stringify(state.to_dict())
	var started := Time.get_ticks_usec()
	var result := Rules.resolve(catalog, state, context, id, choice)
	_refused.append(Time.get_ticks_usec() - started)
	return _ok(
		(
			result.status == expected
			and result.candidate == null
			and JSON.stringify(state.to_dict()) == before
		),
		"exact refusal leaves original: " + id
	)


func _round_trip(state: StoryCampaignState, index: int) -> StoryCampaignState:
	var before := JSON.stringify(state.to_dict())
	var started := Time.get_ticks_usec()
	var raw: Variant = DataConvert.parse_json(before)
	var restored := StoryCampaignState.read(raw)
	_snapshots.append(Time.get_ticks_usec() - started)
	if not _ok(
		restored != null and JSON.stringify(restored.to_dict()) == before,
		"exact roundtrip " + str(index)
	):
		return null
	var malformed := restored.to_dict()
	var knowledge: Dictionary = malformed["knowledge"]
	var reports: Dictionary = knowledge["hero"]
	var report: Dictionary = reports[_id("clue", index)]
	report["day"] = DAY + 0.5
	if not _ok(StoryCampaignState.read(malformed) == null, "fractional report day refused"):
		return null
	return restored


func _invalid_catalogs(raw: Dictionary) -> bool:
	var mutations: Array[Dictionary] = [
		{"actor": "ghost"},
		{"trigger": 7},
		{"priority": 100.5},
		{"category": []},
		{"requires": [{"knows": "not_registered"}]},
		{"requires": [{"relation": "not_registered", "is": "trusted"}]},
		{
			"choices":
			[
				{
					"id": "go",
					"effects": [{"kind": "set_fact", "fact": "not_registered", "value": true}]
				}
			]
		}
	]
	for mutation in mutations:
		var draft := raw.duplicate(true)
		var rows: Array = draft["events"]
		var last: Dictionary = rows[-1]
		last.merge(mutation, true)
		var broken := StoryEventCatalog.parse(JSON.stringify(draft))
		if not _ok(
			not broken.errors.is_empty() and broken.events_for("arrival").is_empty(),
			"last malformed row invalidates whole draft"
		):
			return false
	return true


func _invalid_values() -> bool:
	# Wrong primitive at every level must yield diagnostics, not an engine error.
	for raw: Variant in [null, true, 0, 3.14, "x", [], {"version": 1}]:
		if not _ok(
			not StoryEventCatalog.parse(JSON.stringify(raw)).errors.is_empty(), "malformed root"
		):
			return false
	return true


static func _statistics(samples: PackedInt64Array) -> Dictionary:
	var ordered := samples.duplicate()
	ordered.sort()
	return {
		"count": ordered.size(),
		"p50": ordered[ordered.size() / 2],
		"p95": ordered[ceili(ordered.size() * 0.95) - 1],
		"max": ordered[-1]
	}


func _ok(condition: bool, description: String) -> bool:
	_checks += 1
	if not condition:
		printerr("STORY_EVENT_STRESS_FAILED: " + description)
	return condition
