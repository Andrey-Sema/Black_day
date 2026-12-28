class_name StoryEventCatalog
extends RefCounted
## Compiles story-only data into a closed vocabulary. A draft with any diagnostics is
## unusable; no partially valid content may offer options in a live campaign.

enum Predicate { FACT, KNOWS, RELATION, REMEMBERS }
enum Mutation { SET_FACT, OBSERVE, SET_RELATION, REMEMBER }
enum Category { MANDATORY, CONDITIONAL, DYNAMIC, ATMOSPHERIC }

const VERSION := 1
const MAX_LOCALIZATION_KEY := 96
## A bounded author sort rank, not a probability, timer, or game balance value.
const MAX_PRIORITY := 100
const CATEGORIES: Dictionary[String, Category] = {
	"mandatory": Category.MANDATORY,
	"conditional": Category.CONDITIONAL,
	"dynamic": Category.DYNAMIC,
	"atmospheric": Category.ATMOSPHERIC,
}


class MemoryEntry:
	var tag: String
	var context: String


class Condition:
	var kind: Predicate
	var fact: String
	var value: bool
	var target: String
	var relation: String
	var memory: String


class Effect:
	var kind: Mutation
	var fact: String
	var value: bool
	var actor: String
	var source: String
	var grade: String
	var target: String
	var relation: String
	var memory: String
	var memory_tag: String
	var memory_context: String


class Choice:
	var id: String
	var label_key: String
	var requires: Array[Condition] = []
	var effects: Array[Effect] = []


class Event:
	var id: String
	var trigger: String
	var actor: String
	var from_day: int
	var through_day: int
	var category: Category
	var priority: int
	var author_order: int
	var title_key: String
	var body_key: String
	var requires: Array[Condition] = []
	var choices: Dictionary[String, Choice] = {}


var errors: PackedStringArray = []
var _actors: Dictionary[String, bool] = {}
var _facts: Dictionary[String, bool] = {}
var _relation_states: Dictionary[String, bool] = {}
var _memories: Dictionary[String, MemoryEntry] = {}
var _localization_keys: Dictionary[String, bool] = {}
var _events: Dictionary[String, Event] = {}
var _by_trigger: Dictionary[String, PackedStringArray] = {}


static func parse(text: String) -> StoryEventCatalog:
	var catalog := StoryEventCatalog.new()
	var root := catalog._object(
		DataConvert.parse_json(text),
		"story_events",
		["version", "actors", "facts", "events"],
		["relation_states", "memories", "localization_keys"]
	)
	if root.is_empty():
		return catalog
	if not _whole_number(root["version"], VERSION, VERSION):
		catalog._error("story_events.version", "expected version %d" % VERSION)
	catalog._actors = catalog._ids(root["actors"], "story_events.actors")
	catalog._facts = catalog._ids(root["facts"], "story_events.facts")
	catalog._relation_states = catalog._ids(
		root.get("relation_states", []), "story_events.relation_states"
	)
	catalog._read_memories(root.get("memories", []))
	catalog._read_localization_keys(root.get("localization_keys", []))
	catalog._read_events(root["events"])
	catalog._order_events()
	return catalog


func event(id: String) -> Event:
	return _events.get(id) if errors.is_empty() else null


func events_for(trigger: String) -> PackedStringArray:
	if not errors.is_empty():
		return []
	var ids: PackedStringArray = _by_trigger.get(trigger, PackedStringArray())
	return ids.duplicate()


func _read_localization_keys(raw: Variant) -> void:
	var rows := _list(raw, "story_events.localization_keys")
	for index in rows.size():
		var place := "story_events.localization_keys[%d]" % index
		var key := _key(rows[index], place)
		if key.is_empty():
			continue
		if _localization_keys.has(key):
			_error(place, "duplicate localization key " + key)
		_localization_keys[key] = true


func _read_memories(raw: Variant) -> void:
	var rows := _list(raw, "story_events.memories")
	for index in rows.size():
		var place := "story_events.memories[%d]" % index
		var row := _object(rows[index], place, ["id", "tag", "context"])
		if row.is_empty():
			continue
		var id := _id(row["id"], place + ".id")
		var memory := MemoryEntry.new()
		memory.tag = _id(row["tag"], place + ".tag")
		memory.context = _id(row["context"], place + ".context")
		if id.is_empty():
			continue
		if _memories.has(id):
			_error(place + ".id", "duplicate memory ID " + id)
			continue
		_memories[id] = memory


func _read_events(raw: Variant) -> void:
	var rows := _list(raw, "story_events.events")
	for index in rows.size():
		var path := "story_events.events[%d]" % index
		var row := _object(
			rows[index],
			path,
			["id", "trigger", "actor", "choices"],
			["from_day", "through_day", "requires", "category", "priority", "presentation"]
		)
		if row.is_empty():
			continue
		var entry := Event.new()
		entry.id = _id(row["id"], path + ".id")
		entry.actor = _ref(row["actor"], _actors, path + ".actor")
		entry.trigger = _id(row["trigger"], path + ".trigger")
		entry.category = _category(row.get("category", "conditional"), path + ".category")
		entry.priority = _priority(row.get("priority", 0), path + ".priority")
		entry.author_order = index
		entry.from_day = _day(row.get("from_day", 0), path + ".from_day")
		entry.through_day = _day(
			row.get("through_day", StoryCampaignState.MAX_DAY), path + ".through_day"
		)
		if entry.from_day > entry.through_day:
			_error(path, "from_day must not be later than through_day")
		var inherited: Dictionary[String, String] = {}
		entry.requires = _conditions(
			row.get("requires", []), path + ".requires", entry.actor, inherited
		)
		entry.choices = _choices(row["choices"], path + ".choices", entry.actor, inherited)
		_presentation(entry, row.get("presentation"), path)
		if entry.id.is_empty():
			continue
		if _events.has(entry.id):
			_error(path + ".id", "duplicate event ID " + entry.id)
			continue
		_events[entry.id] = entry
		var ids: PackedStringArray = _by_trigger.get(entry.trigger, PackedStringArray())
		ids.append(entry.id)
		_by_trigger[entry.trigger] = ids


func _order_events() -> void:
	for trigger in _by_trigger:
		var order: Array[String] = []
		for id in _by_trigger[trigger]:
			order.append(id)
		order.sort_custom(_before)
		_by_trigger[trigger] = PackedStringArray(order)


func _before(left: String, right: String) -> bool:
	var a := _events[left]
	var b := _events[right]
	if a.priority != b.priority:
		return a.priority > b.priority
	# Preserve v1 draft order when neither event has a positive priority.
	return a.id < b.id if a.priority > 0 else a.author_order < b.author_order


func _choices(
	raw: Variant, path: String, actor: String, inherited: Dictionary[String, String]
) -> Dictionary[String, Choice]:
	var options: Dictionary[String, Choice] = {}
	var rows := _list(raw, path)
	if rows.is_empty():
		_error(path, "expected at least one choice")
	for index in rows.size():
		var place := "%s[%d]" % [path, index]
		var row := _object(rows[index], place, ["id", "effects"], ["requires", "label_key"])
		if row.is_empty():
			continue
		var option := Choice.new()
		option.id = _id(row["id"], place + ".id")
		if row.has("label_key"):
			option.label_key = _key_ref(row["label_key"], place + ".label_key")
		# Different answers are alternatives, not a single conjunction.
		var constraints := inherited.duplicate()
		option.requires = _conditions(
			row.get("requires", []), place + ".requires", actor, constraints
		)
		option.effects = _effects(row["effects"], place + ".effects")
		if option.id.is_empty():
			continue
		if options.has(option.id):
			_error(place + ".id", "duplicate choice ID " + option.id)
			continue
		options[option.id] = option
	return options


func _presentation(entry: Event, raw: Variant, path: String) -> void:
	if raw == null:
		for option: Choice in entry.choices.values():
			if not option.label_key.is_empty():
				_error(path + ".choices", "label_key requires event presentation")
		return
	var fields := _object(raw, path + ".presentation", ["title_key", "body_key"])
	if fields.is_empty():
		return
	entry.title_key = _key_ref(fields["title_key"], path + ".presentation.title_key")
	entry.body_key = _key_ref(fields["body_key"], path + ".presentation.body_key")
	var seen: Dictionary[String, bool] = {}
	_unique_key(entry.title_key, seen, path + ".presentation.title_key")
	_unique_key(entry.body_key, seen, path + ".presentation.body_key")
	for option: Choice in entry.choices.values():
		var place := path + ".choice." + option.id + ".label_key"
		if option.label_key.is_empty():
			_error(place, "required for event presentation")
		else:
			_unique_key(option.label_key, seen, place)


func _unique_key(key: String, seen: Dictionary[String, bool], path: String) -> void:
	if key.is_empty():
		return
	if seen.has(key):
		_error(path, "duplicate presentation key " + key)
	seen[key] = true


func _key(raw: Variant, path: String) -> String:
	if raw is String:
		var key: String = raw
		if key.length() <= MAX_LOCALIZATION_KEY and _valid_key(key):
			return key
	_error(path, "expected a lowercase dot-separated localization key")
	return ""


static func _valid_key(key: String) -> bool:
	var parts := key.split(".")
	if parts.size() < 2:
		return false
	for part in parts:
		if not StoryCatalog.valid_id(part):
			return false
	return true


func _key_ref(raw: Variant, path: String) -> String:
	var key := _key(raw, path)
	if not key.is_empty() and not _localization_keys.has(key):
		_error(path, "unknown localization key " + key)
	return key


func _conditions(
	raw: Variant, path: String, actor: String, constraints: Dictionary[String, String]
) -> Array[Condition]:
	var result: Array[Condition] = []
	var rows := _list(raw, path)
	for index in rows.size():
		var place := "%s[%d]" % [path, index]
		if not rows[index] is Dictionary:
			_error(place, "expected a predicate object")
			continue
		var row: Dictionary = rows[index]
		var predicate := Condition.new()
		var errors_before := errors.size()
		if row.has("fact"):
			if _object(row, place, ["fact", "is"]).is_empty():
				continue
			predicate.kind = Predicate.FACT
			predicate.fact = _ref(row["fact"], _facts, place + ".fact")
			predicate.value = _boolean(row["is"], place + ".is")
		elif row.has("knows"):
			if _object(row, place, ["knows"]).is_empty():
				continue
			predicate.kind = Predicate.KNOWS
			predicate.fact = _ref(row["knows"], _facts, place + ".knows")
		elif row.has("relation"):
			if _object(row, place, ["relation", "is"]).is_empty():
				continue
			predicate.kind = Predicate.RELATION
			predicate.target = _relation_target(row["relation"], actor, place + ".relation")
			predicate.relation = _ref(row["is"], _relation_states, place + ".is")
		elif row.has("remembers"):
			if _object(row, place, ["remembers"]).is_empty():
				continue
			predicate.kind = Predicate.REMEMBERS
			predicate.memory = _memory_id(row["remembers"], place + ".remembers")
		else:
			_error(place, "expected a fact, knows, relation or remembers predicate")
			continue
		if errors.size() == errors_before:
			_register_condition(predicate, constraints, place)
		result.append(predicate)
	return result


func _register_condition(
	condition: Condition, constraints: Dictionary[String, String], path: String
) -> void:
	# A fact has one boolean value and the current actor has one qualitative
	# relation to each target. Knowledge and memory are independent slots.
	var field: String
	var value: String
	match condition.kind:
		Predicate.FACT:
			field = "fact " + condition.fact
			value = str(condition.value)
		Predicate.RELATION:
			field = "relation " + condition.target
			value = condition.relation
		_:
			return
	if constraints.has(field) and constraints[field] != value:
		_error(path, "contradictory %s: requires %s and %s" % [field, constraints[field], value])
		return
	constraints[field] = value


func _effects(raw: Variant, path: String) -> Array[Effect]:
	var result: Array[Effect] = []
	var seen: Dictionary[String, bool] = {}
	var rows := _list(raw, path)
	for index in rows.size():
		var place := "%s[%d]" % [path, index]
		if not rows[index] is Dictionary:
			_error(place, "expected an effect object")
			continue
		var row: Dictionary = rows[index]
		var effect := _effect(row, place)
		if effect == null:
			continue
		# One batch never writes the same typed slot twice.
		var field := effect.fact
		if effect.kind == Mutation.SET_RELATION:
			field = effect.target
		elif effect.kind == Mutation.REMEMBER:
			field = effect.memory
		var target := "%d:%s:%s" % [effect.kind, effect.actor, field]
		if seen.has(target):
			_error(place, "duplicate effect target " + target)
			continue
		seen[target] = true
		result.append(effect)
	return result


func _effect(row: Dictionary, path: String) -> Effect:
	var effect := Effect.new()
	match row.get("kind"):
		"set_fact":
			if _object(row, path, ["kind", "fact", "value"]).is_empty():
				return null
			effect.kind = Mutation.SET_FACT
			effect.value = _boolean(row["value"], path + ".value")
		"observe":
			if _object(row, path, ["kind", "fact", "actor", "source", "grade", "claim"]).is_empty():
				return null
			effect.kind = Mutation.OBSERVE
			effect.actor = _ref(row["actor"], _actors, path + ".actor")
			effect.source = _id(row["source"], path + ".source")
			effect.grade = _id(row["grade"], path + ".grade")
			if effect.grade not in StoryCampaignState.GRADES:
				_error(path + ".grade", "unknown observation grade " + effect.grade)
			effect.value = _boolean(row["claim"], path + ".claim")
		"set_relation":
			return _relation_effect(row, path)
		"remember":
			return _remember_effect(row, path)
		_:
			_error(path + ".kind", "unknown effect kind")
			return null
	effect.fact = _ref(row["fact"], _facts, path + ".fact")
	return effect


func _relation_effect(row: Dictionary, path: String) -> Effect:
	if _object(row, path, ["kind", "actor", "target", "value"]).is_empty():
		return null
	var effect := Effect.new()
	effect.kind = Mutation.SET_RELATION
	effect.actor = _ref(row["actor"], _actors, path + ".actor")
	effect.target = _relation_target(row["target"], effect.actor, path + ".target")
	effect.relation = _ref(row["value"], _relation_states, path + ".value")
	return effect


func _remember_effect(row: Dictionary, path: String) -> Effect:
	if _object(row, path, ["kind", "actor", "memory", "source"]).is_empty():
		return null
	var effect := Effect.new()
	effect.kind = Mutation.REMEMBER
	effect.actor = _ref(row["actor"], _actors, path + ".actor")
	effect.source = _id(row["source"], path + ".source")
	effect.memory = _memory_id(row["memory"], path + ".memory")
	var definition: MemoryEntry = _memories.get(effect.memory)
	if definition != null:
		effect.memory_tag = definition.tag
		effect.memory_context = definition.context
	return effect


func _memory_id(raw: Variant, path: String) -> String:
	var id := _id(raw, path)
	if not id.is_empty() and not _memories.has(id):
		_error(path, "unknown memory " + id)
	return id


func _object(
	raw: Variant, path: String, required: Array[String], optional: Array[String] = []
) -> Dictionary:
	if not raw is Dictionary:
		_error(path, "expected an object")
		return {}
	var value: Dictionary = raw
	var valid := true
	for key: Variant in value:
		var field := str(key)
		if field not in required and field not in optional:
			_error(path + "." + field, "unknown field")
			valid = false
	for field in required:
		if not value.has(field):
			_error(path + "." + field, "missing field")
			valid = false
	return value if valid else {}


func _list(raw: Variant, path: String) -> Array:
	if raw is Array:
		var rows: Array = raw
		return rows
	_error(path, "expected an array")
	return []


func _ids(raw: Variant, path: String) -> Dictionary[String, bool]:
	var result: Dictionary[String, bool] = {}
	var rows := _list(raw, path)
	for index in rows.size():
		var place := "%s[%d]" % [path, index]
		var id := _id(rows[index], place)
		if id.is_empty():
			continue
		if result.has(id):
			_error(place, "duplicate ID " + id)
		result[id] = true
	return result


func _id(raw: Variant, path: String) -> String:
	if raw is String:
		var id: String = raw
		if StoryCatalog.valid_id(id):
			return id
	_error(path, "expected a lowercase ASCII ID of 1–28 characters")
	return ""


func _ref(raw: Variant, known: Dictionary[String, bool], path: String) -> String:
	var id := _id(raw, path)
	if not id.is_empty() and not known.has(id):
		_error(path, "unknown ID " + id)
	return id


func _relation_target(raw: Variant, actor: String, path: String) -> String:
	var target := _ref(raw, _actors, path)
	if not target.is_empty() and target == actor:
		_error(path, "relation target must differ from its actor")
	return target


func _boolean(raw: Variant, path: String) -> bool:
	if not raw is bool:
		_error(path, "expected a boolean")
	return DataConvert.to_bool(raw)


func _category(raw: Variant, path: String) -> Category:
	var label := _id(raw, path)
	if CATEGORIES.has(label):
		return CATEGORIES[label]
	if not label.is_empty():
		_error(path, "unknown event category " + label)
	return Category.CONDITIONAL


func _priority(raw: Variant, path: String) -> int:
	if not _whole_number(raw, 0, MAX_PRIORITY):
		_error(path, "expected a whole priority between 0 and %d" % MAX_PRIORITY)
		return 0
	return DataConvert.to_int(raw)


func _day(raw: Variant, path: String) -> int:
	if not _whole_number(raw, 0, StoryCampaignState.MAX_DAY):
		_error(path, "expected a whole non-negative campaign day")
		return 0
	return DataConvert.to_int(raw)


static func _whole_number(raw: Variant, lower: int, upper: int) -> bool:
	if not raw is int and not raw is float:
		return false
	var number := DataConvert.to_float(raw)
	return is_finite(number) and number >= lower and number <= upper and floorf(number) == number


func _error(path: String, detail: String) -> void:
	errors.append("%s: %s" % [path, detail])
