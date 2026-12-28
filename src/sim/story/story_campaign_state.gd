class_name StoryCampaignState
extends RefCounted
## Persistent narrative portion of the strategic prototype. World facts and a character's
## available information are independent. Nothing here owns calendar, army or gold.

const GRADES: Array[String] = ["confirmed", "testimony", "suspicion", "rumor", "disinformation"]
## Defensive input bounds, not combat, relationship or story tuning.
const MAX_FACTS: int = 2048
const MAX_CHOICES: int = 2048
const MAX_RELATIONS: int = 1024
const MAX_OBSERVATIONS: int = 4096
const MAX_DAY: int = 1000000
const MAX_MEMORIES: int = 1024
const LEGACY_FIELDS: int = 4
const CURRENT_FIELDS: int = 5

var _facts: Dictionary[String, bool] = {}
var _choices: Dictionary[String, String] = {}
var _relations: Dictionary[String, Dictionary] = {}
var _knowledge: Dictionary[String, Dictionary] = {}
var _memories: Dictionary[String, Dictionary] = {}
var _relation_count: int
var _observation_count: int
var _memory_count: int


func has_fact(id: String) -> bool:
	return _facts.has(id)


func fact(id: String) -> bool:
	return _facts.get(id, false)


func facts() -> Dictionary[String, bool]:
	return _facts.duplicate()


func set_fact(id: String, value: bool) -> bool:
	if not StoryCatalog.valid_id(id) or (not _facts.has(id) and _facts.size() >= MAX_FACTS):
		return false
	_facts[id] = value
	return true


func choice_for(occurrence: String) -> String:
	return _choices.get(occurrence, "")


func choices() -> Dictionary[String, String]:
	return _choices.duplicate()


## An occurrence, not a dialogue line, gets at most one committed choice.
func record_choice(occurrence: String, option: String) -> bool:
	if (
		not StoryCatalog.valid_id(occurrence)
		or not StoryCatalog.valid_id(option)
		or _choices.has(occurrence)
		or _choices.size() >= MAX_CHOICES
	):
		return false
	_choices[occurrence] = option
	return true


func relation(actor: String, target: String) -> String:
	var targets: Dictionary = _relations.get(actor, {})
	return str(targets.get(target, ""))


## A named directional state, not a global score or a commitment about gameplay balance.
func set_relation(actor: String, target: String, state: String) -> bool:
	if not _valid_pair(actor, target) or not StoryCatalog.valid_id(state) or actor == target:
		return false
	var targets: Dictionary = _relations.get(actor, {})
	if not targets.has(target):
		if _relation_count >= MAX_RELATIONS:
			return false
		_relation_count += 1
	targets[target] = state
	_relations[actor] = targets
	return true


## Reports are attributed to an observer and source, with no implicit disclosure to other actors.
## A later report can revise a belief; it does not change the world fact.
func observe(
	actor: String, fact_id: String, source: String, grade: String, day: int, claim: bool = true
) -> bool:
	if (
		not _valid_pair(actor, fact_id)
		or not StoryCatalog.valid_id(source)
		or grade not in GRADES
		or day < 0
		or day > MAX_DAY
	):
		return false
	var reports: Dictionary = _knowledge.get(actor, {})
	var before: Dictionary = reports.get(fact_id, {})
	if before.is_empty():
		if _observation_count >= MAX_OBSERVATIONS:
			return false
		_observation_count += 1
	elif day < DataConvert.to_int(before.get("day")):
		return false
	reports[fact_id] = {"source": source, "grade": grade, "day": day, "claim": claim}
	_knowledge[actor] = reports
	return true


func observation(actor: String, fact_id: String) -> Dictionary:
	var reports: Dictionary = _knowledge.get(actor, {})
	var report: Dictionary = reports.get(fact_id, {})
	return report.duplicate()


## Narrow conditions should require confirmation, not merely that a rumor was heard.
func knows(actor: String, fact_id: String) -> bool:
	var reports: Dictionary = _knowledge.get(actor, {})
	var report: Dictionary = reports.get(fact_id, {})
	return _confirmed(report)


func knowledge_of(actor: String) -> PackedStringArray:
	var out := PackedStringArray()
	var reports: Dictionary = _knowledge.get(actor, {})
	for fact_id: String in reports:
		var report: Dictionary = reports[fact_id]
		if _confirmed(report):
			out.append(fact_id)
	out.sort()
	return out


## Significant authored experiences are immutable once committed. No automatic memory is
## created by a world flag, relation change or another character's choice/report.
func remember(
	actor: String,
	memory_id: String,
	event_id: String,
	source: String,
	day: int,
	tag: String,
	context_id: String
) -> bool:
	for id: String in [actor, memory_id, event_id, source, tag, context_id]:
		if not StoryCatalog.valid_id(id):
			return false
	if day < 0 or day > MAX_DAY or _memory_count >= MAX_MEMORIES:
		return false
	var actor_memories: Dictionary = _memories.get(actor, {})
	if actor_memories.has(memory_id):
		return false
	actor_memories[memory_id] = {
		"event": event_id,
		"source": source,
		"day": day,
		"tag": tag,
		"context": context_id,
	}
	_memories[actor] = actor_memories
	_memory_count += 1
	return true


func remembers(actor: String, memory_id: String) -> bool:
	var actor_memories: Dictionary = _memories.get(actor, {})
	return actor_memories.has(memory_id)


func memory(actor: String, memory_id: String) -> Dictionary:
	var actor_memories: Dictionary = _memories.get(actor, {})
	var record: Dictionary = actor_memories.get(memory_id, {})
	return record.duplicate()


func memories_of(actor: String) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var actor_memories: Dictionary = _memories.get(actor, {})
	for id: String in actor_memories:
		var row := memory(actor, id)
		row["id"] = id
		rows.append(row)
	rows.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var a_day := DataConvert.to_int(a.get("day"))
			var b_day := DataConvert.to_int(b.get("day"))
			return a_day < b_day if a_day != b_day else str(a["id"]) < str(b["id"])
	)
	return rows


func latest_memory_day() -> int:
	var latest := 0
	for actor_memories: Dictionary in _memories.values():
		for record: Dictionary in actor_memories.values():
			latest = maxi(latest, DataConvert.to_int(record.get("day")))
	return latest


## Latest observation timestamp across characters; validation only, not a UI projection.
func latest_observation_day() -> int:
	var latest := 0
	for reports: Dictionary in _knowledge.values():
		for report: Dictionary in reports.values():
			latest = maxi(latest, DataConvert.to_int(report.get("day")))
	return latest


## Same-run slot progression cannot forget or revise committed immutable records.
## Facts, current relations and latest reports are deliberately not compared here.
func preserves_history_of(previous: StoryCampaignState) -> bool:
	if previous == null:
		return false
	for id: String in previous._choices:
		if _choices.get(id, "") != previous._choices[id]:
			return false
	for actor: String in previous._memories:
		var old_records: Dictionary = previous._memories[actor]
		var records: Dictionary = _memories.get(actor, {})
		for id: String in old_records:
			if not records.has(id) or records[id] != old_records[id]:
				return false
	return true


func to_dict() -> Dictionary:
	return {
		"facts": facts(),
		"choices": choices(),
		"relations": _relations.duplicate(true),
		"knowledge": _knowledge.duplicate(true),
		"memories": _memories.duplicate(true),
	}


static func read(raw: Variant) -> StoryCampaignState:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() not in [LEGACY_FIELDS, CURRENT_FIELDS]
		or not data.get("facts") is Dictionary
		or not data.get("choices") is Dictionary
		or not data.get("relations") is Dictionary
		or not data.get("knowledge") is Dictionary
	):
		return null
	if data.size() == CURRENT_FIELDS and not data.get("memories") is Dictionary:
		return null
	if data.size() == LEGACY_FIELDS and data.has("memories"):
		return null
	var state := StoryCampaignState.new()
	var facts_data: Dictionary = data["facts"]
	var choice_data: Dictionary = data["choices"]
	var relation_data: Dictionary = data["relations"]
	var knowledge_data: Dictionary = data["knowledge"]
	if not state._read_decisions(facts_data, choice_data):
		return null
	if not state._read_relations(relation_data) or not state._read_knowledge(knowledge_data):
		return null
	if data.has("memories"):
		var memories_data: Dictionary = data["memories"]
		if not state._read_memories(memories_data):
			return null
	return state


func _read_decisions(flag_data: Dictionary, choice_data: Dictionary) -> bool:
	for id: Variant in flag_data:
		var value: Variant = flag_data[id]
		if (
			not id is String
			or not value is bool
			or not set_fact(str(id), DataConvert.to_bool(value))
		):
			return false
	for id: Variant in choice_data:
		var value: Variant = choice_data[id]
		if not id is String or not value is String or not record_choice(str(id), str(value)):
			return false
	return true


func _read_relations(data: Dictionary) -> bool:
	for actor: Variant in data:
		var raw: Variant = data[actor]
		if not actor is String or not raw is Dictionary:
			return false
		var targets: Dictionary = raw
		if targets.is_empty():
			return false
		for target: Variant in targets:
			var value: Variant = targets[target]
			if (
				not target is String
				or not value is String
				or not set_relation(str(actor), str(target), str(value))
			):
				return false
	return true


func _read_knowledge(data: Dictionary) -> bool:
	for actor: Variant in data:
		var raw: Variant = data[actor]
		if not actor is String or not raw is Dictionary:
			return false
		var reports: Dictionary = raw
		if reports.is_empty():
			return false
		for fact_id: Variant in reports:
			if (
				not fact_id is String
				or not _read_observation(str(actor), str(fact_id), reports[fact_id])
			):
				return false
	return true


func _read_observation(actor: String, fact_id: String, raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var report: Dictionary = raw
	if (
		report.size() != 4
		or not report.get("source") is String
		or not report.get("grade") is String
		or not report.get("claim") is bool
	):
		return false
	var day: Variant = report.get("day")
	if not (day is int or day is float):
		return false
	var number: float = day
	if not is_finite(number) or number < 0.0 or number > MAX_DAY or floorf(number) != number:
		return false
	return observe(
		actor,
		fact_id,
		str(report["source"]),
		str(report["grade"]),
		int(number),
		DataConvert.to_bool(report["claim"])
	)


func _read_memories(data: Dictionary) -> bool:
	for actor: Variant in data:
		var raw: Variant = data[actor]
		if not actor is String or not raw is Dictionary:
			return false
		var actor_memories: Dictionary = raw
		if actor_memories.is_empty():
			return false
		for id: Variant in actor_memories:
			if not id is String or not _read_memory(str(actor), str(id), actor_memories[id]):
				return false
	return true


func _read_memory(actor: String, memory_id: String, raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var record: Dictionary = raw
	if record.size() != 5:
		return false
	for field: String in ["event", "source", "tag", "context"]:
		if not record.get(field) is String:
			return false
	var day := SquadCommand.read_int(record.get("day"))
	return remember(
		actor,
		memory_id,
		str(record["event"]),
		str(record["source"]),
		day,
		str(record["tag"]),
		str(record["context"])
	)


static func _valid_pair(first: String, second: String) -> bool:
	return StoryCatalog.valid_id(first) and StoryCatalog.valid_id(second)


static func _confirmed(report: Dictionary) -> bool:
	return str(report.get("grade", "")) == "confirmed" and DataConvert.to_bool(report.get("claim"))
