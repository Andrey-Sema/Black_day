class_name StoryEventChapter
extends RefCounted
## Authored Road to Reinhard events, evaluated only at a strategic boundary.
## The facade supplies observed location, calendar, and control. No direct writes to
## campaign, clock, resources or save; the accepted story is a transaction candidate.

const PATH := "res://data/story_events_road.json"
const ACTOR := "ferdinand"

var catalog: StoryEventCatalog
var english: Dictionary[String, String] = {}
var errors: PackedStringArray = []


static func load_default() -> StoryEventChapter:
	return parse(FileAccess.get_file_as_string(PATH))


static func parse(text: String) -> StoryEventChapter:
	var source := StoryEventChapter.new()
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		source.errors.append("road events: expected an object")
		return source
	var data: Dictionary = raw
	var fallback: Variant = data.get("english")
	if not fallback is Dictionary or not data.get("_doc") is String:
		source.errors.append("road events: missing English fallback or author note")
		return source
	var strings: Dictionary = fallback
	var keys: Variant = data.get("localization_keys")
	if not keys is Array or strings.size() != (keys as Array).size():
		source.errors.append("road events: incomplete fallback registry")
		return source
	for key: Variant in keys as Array:
		if not key is String or not strings.get(key) is String or str(strings[key]).is_empty():
			source.errors.append("road events: missing fallback for %s" % key)
		else:
			source.english[str(key)] = str(strings[key])
	data.erase("english")
	data.erase("_doc")
	source.catalog = StoryEventCatalog.parse(JSON.stringify(data, "", false))
	source.errors.append_array(source.catalog.errors)
	return source


func offers(
	state: StoryCampaignState, day: int, node: String, river_lost: bool, quarry_lost: bool
) -> Array[StoryEventRules.Offer]:
	var result: Array[StoryEventRules.Offer] = []
	if not errors.is_empty() or state == null:
		return result
	for trigger: String in _triggers(node, river_lost, quarry_lost):
		var context := StoryEventRules.Context.new(trigger, ACTOR, day)
		result.append_array(StoryEventRules.offers(catalog, state, context))
	result.sort_custom(_before)
	return result


func resolve(
	state: StoryCampaignState,
	day: int,
	node: String,
	river_lost: bool,
	quarry_lost: bool,
	event_id: String,
	choice_id: String
) -> StoryCampaignState:
	var shown := offers(state, day, node, river_lost, quarry_lost)
	# Only the top visible event may consume a choice. No caller-supplied trigger or actor.
	if shown.is_empty() or shown[0].id != event_id or choice_id not in shown[0].choices:
		return null
	var entry := catalog.event(event_id)
	var context := StoryEventRules.Context.new(entry.trigger, ACTOR, day)
	var decision := StoryEventRules.resolve(catalog, state, context, event_id, choice_id)
	return decision.candidate if decision.status == StoryEventRules.Status.ACCEPTED else null


static func _triggers(node: String, river_lost: bool, quarry_lost: bool) -> PackedStringArray:
	if node.is_empty():
		return PackedStringArray(["dawn"])
	var result := PackedStringArray(["arrival_" + node, "dawn", "outcome"])
	if river_lost:
		result.append("control_river_lost")
	if quarry_lost:
		result.append("control_quarry_lost")
	return result


static func _before(left: StoryEventRules.Offer, right: StoryEventRules.Offer) -> bool:
	return left.priority > right.priority if left.priority != right.priority else left.id < right.id
