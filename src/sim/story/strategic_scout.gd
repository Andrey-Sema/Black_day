class_name StrategicScout
extends RefCounted
## The road's bounded observation and action journal. It holds no spendable
## cargo and receives observations only from authenticated turn transitions.

const VERSION := 1
const MAX_PURSUERS := 16
const MAX_SEQUENCE := 1000000
const RESOURCES: Array[String] = ["powder", "supplies"]
const SOURCES: Array[String] = ["scout", "contact"]
const CHOICES: Array[String] = ["battle", "withdraw", "bypass"]

var rules: Dictionary
var due_minute := -1
var report_minute := -1
var observations: Dictionary = {}
var sequence := 0
var action: Dictionary = {}


## Convert strictly checked companion data into a campaign-bound policy.
static func authored(
	raw: Variant, army: String, actor: String, goal: String, actors_by_army: Dictionary
) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var data: Dictionary = raw
	if (
		data.size() != 5 + int(data.has("pursuit_delay_minutes"))
		or not data.get("pursuers") is Array
	):
		return {}
	var pursuers := {}
	for id: Variant in data["pursuers"] as Array:
		if not StoryStrategicFunding.valid_id(id) or pursuers.has(id):
			return {}
		pursuers[id] = actors_by_army.get(id, "")
	var candidate := data.duplicate()
	candidate["army"] = army
	candidate["actor"] = actor
	candidate["goal"] = goal
	candidate["pursuers"] = pursuers
	return _rules(candidate)


static func _rules(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var data: Dictionary = raw
	if (
		data.size() != 8 + int(data.has("pursuit_delay_minutes"))
		or not StoryStrategicFunding.valid_id(data.get("army"))
		or not StoryStrategicFunding.valid_id(data.get("actor"))
		or not StoryStrategicFunding.valid_id(data.get("goal"))
		or not data.get("pursuers") is Dictionary
		or not data.get("convoy_capacity") is Dictionary
	):
		return {}
	var pursuers: Dictionary = data["pursuers"]
	if pursuers.is_empty() or pursuers.size() > MAX_PURSUERS:
		return {}
	var army := str(data["army"])
	var actor := str(data["actor"])
	for id: Variant in pursuers:
		if (
			not StoryStrategicFunding.valid_id(id)
			or id == army
			or not StoryStrategicFunding.valid_id(pursuers[id])
			or pursuers[id] == actor
		):
			return {}
	var counts := {}
	for key: String in ["scout_minutes", "scout_memory_minutes", "pursuit_horizon_minutes"]:
		var amount := StoryStrategicFunding.integer(data.get(key))
		if amount < 1 or amount > StrategicTurn.WEEK_MINUTES:
			return {}
		counts[key] = amount
	var capacity: Dictionary = data["convoy_capacity"]
	if capacity.is_empty() or capacity.size() > RESOURCES.size():
		return {}
	var normalized := {}
	for resource: Variant in capacity:
		var amount := StoryStrategicFunding.integer(capacity[resource])
		if resource not in RESOURCES or amount < 1 or amount > StoryStrategicFunding.MAX_AMOUNT:
			return {}
		normalized[resource] = amount
	if data.has("pursuit_delay_minutes"):
		var delay := StoryStrategicFunding.integer(data["pursuit_delay_minutes"])
		if delay < 1 or delay > StrategicTurn.WEEK_MINUTES:
			return {}
		counts["pursuit_delay_minutes"] = delay
	counts["army"] = army
	counts["actor"] = actor
	counts["goal"] = data["goal"]
	counts["pursuers"] = pursuers.duplicate()
	counts["convoy_capacity"] = normalized
	return counts


static func start(policy: Dictionary) -> StrategicScout:
	var checked := _rules(policy)
	if checked.is_empty():
		return null
	var journal := StrategicScout.new()
	journal.rules = checked
	return journal


func write() -> Dictionary:
	return {
		"version": VERSION,
		"rules": rules.duplicate(true),
		"due_minute": due_minute,
		"report_minute": report_minute,
		"observations": observations.duplicate(true),
		"sequence": sequence,
		"action": action.duplicate(true),
	}


static func read(turn: StrategicTurn, raw: Variant) -> StrategicScout:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if data.size() != 7 or StoryStrategicFunding.integer(data.get("version")) != VERSION:
		return null
	var policy: Variant = data.get("rules")
	var journal := start(policy as Dictionary) if policy is Dictionary else null
	if journal == null:
		return null
	var minute := turn.minute()
	journal.due_minute = StoryStrategicFunding.integer(data.get("due_minute"))
	journal.report_minute = StoryStrategicFunding.integer(data.get("report_minute"))
	journal.sequence = StoryStrategicFunding.integer(data.get("sequence"))
	if (
		(journal.due_minute == -1 and data.get("due_minute") != -1)
		or (journal.report_minute == -1 and data.get("report_minute") != -1)
		or journal.due_minute < -1
		or journal.report_minute < -1
		or journal.report_minute > minute
		or journal.sequence < 0
		or journal.sequence > MAX_SEQUENCE
		or not journal._read_journal(turn, data)
	):
		return null
	return journal


func _read_journal(turn: StrategicTurn, data: Dictionary) -> bool:
	if not data.get("observations") is Dictionary or not data.get("action") is Dictionary:
		return false
	if not _read_observations(turn, data["observations"] as Dictionary):
		return false
	var raw_action: Dictionary = data["action"]
	action = _action_shape(turn, raw_action)
	if action.is_empty() and not raw_action.is_empty():
		return false
	if (
		(sequence == 0) != action.is_empty()
		or (sequence == 0 and (due_minute != -1 or report_minute != -1))
	):
		return false
	if due_minute >= 0:
		var span := DataConvert.to_int(rules["scout_minutes"])
		if due_minute <= turn.minute() or due_minute > turn.minute() + span:
			return false
	return true


func _read_observations(turn: StrategicTurn, sightings: Dictionary) -> bool:
	var foes: Dictionary = rules["pursuers"]
	if sightings.size() > foes.size():
		return false
	for id: Variant in sightings:
		if not foes.has(id):
			return false
		var row := _sighting(turn, sightings[id])
		if row.is_empty():
			return false
		observations[id] = row
	return true


func _sighting(turn: StrategicTurn, raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	var stamp := StoryStrategicFunding.integer(row.get("minute"))
	var remains := StoryStrategicFunding.integer(row.get("remaining"))
	if row.size() != 6 or stamp < 0 or stamp > turn.minute() or row.get("source") not in SOURCES:
		return {}
	for key: String in ["node", "from", "to"]:
		if not row.get(key) is String:
			return {}
	var node := str(row["node"])
	var from := str(row["from"])
	var to := str(row["to"])
	var map := turn.road_map()
	if not node.is_empty():
		if not map.has_node(node) or not from.is_empty() or not to.is_empty() or remains != 0:
			return {}
	elif remains <= 0 or remains > map.road_minutes(from, to):
		return {}
	return {
		"minute": stamp,
		"source": row["source"],
		"node": node,
		"from": from,
		"to": to,
		"remaining": remains,
	}


func _action_shape(turn: StrategicTurn, row: Dictionary) -> Dictionary:
	match row.get("kind"):
		"scout":
			return {"kind": "scout"} if row.size() == 1 else {}
		"transfer":
			var amount := StoryStrategicFunding.integer(row.get("amount"))
			if (
				row.size() == 4
				and (rules["convoy_capacity"] as Dictionary).has(row.get("resource"))
				and amount > 0
				and amount <= StoryStrategicFunding.MAX_AMOUNT
				and row.get("load") is bool
			):
				return {
					"kind": "transfer",
					"resource": row["resource"],
					"amount": amount,
					"load": row["load"]
				}
		"encounter":
			var at_half := StoryStrategicFunding.integer(row.get("at_half"))
			if (
				row.size() == 5
				and (rules["pursuers"] as Dictionary).has(row.get("enemy"))
				and row.get("choice") in CHOICES
				and at_half >= 0
				and at_half <= turn.minute() * 2
				and row.get("argument") is String
				and (
					str(row["argument"]).is_empty()
					or StoryStrategicFunding.valid_id(row["argument"])
				)
			):
				return {
					"kind": "encounter",
					"enemy": row["enemy"],
					"at_half": at_half,
					"choice": row["choice"],
					"argument": row["argument"],
				}
	return {}


func record(turn: StrategicTurn, decision: Dictionary) -> bool:
	var checked := _action_shape(turn, decision)
	if checked.is_empty() or sequence >= MAX_SEQUENCE:
		return false
	sequence += 1
	action = checked
	return true


func observe(turn: StrategicTurn, enemy: String, source: String) -> void:
	var position := turn.position(enemy)
	var left := 0
	if position.has("elapsed"):
		left = DataConvert.to_int(position["duration"]) - DataConvert.to_int(position["elapsed"])
	var row := _sighting(
		turn,
		{
			"minute": turn.minute(),
			"source": source,
			"node": position.get("node", ""),
			"from": position.get("from", ""),
			"to": position.get("to", ""),
			"remaining": left,
		}
	)
	if not row.is_empty() and (rules["pursuers"] as Dictionary).has(enemy):
		observations[enemy] = row


func finish_scout(turn: StrategicTurn) -> void:
	var map := turn.road_map()
	var own := turn.position(str(rules["army"]))
	var home := str(own.get("node", ""))
	for enemy: String in rules["pursuers"]:
		var pos := turn.position(enemy)
		var node := str(pos.get("node", ""))
		if (
			not home.is_empty()
			and (
				node == home
				or map.road_minutes(home, node) > 0
				or pos.get("from") == home
				or pos.get("to") == home
			)
		):
			observe(turn, enemy, "scout")
	report_minute = turn.minute()
	due_minute = -1


## Read-only projections. No query of an unseen enemy's live route or position.
func intel(minute: int) -> Dictionary:
	var rows := {}
	for enemy: String in observations:
		var known := (observations[enemy] as Dictionary).duplicate()
		var age := minute - DataConvert.to_int(known["minute"])
		var stale := age >= DataConvert.to_int(rules["scout_memory_minutes"])
		var estimate := DataConvert.to_int(known["remaining"]) - age
		var horizon := DataConvert.to_int(rules["pursuit_horizon_minutes"])
		known["age"] = age
		known["stale"] = stale
		known["eta_minutes"] = (
			estimate if not stale and estimate > 0 and estimate <= horizon else -1
		)
		known.erase("remaining")
		rows[enemy] = known
	return rows
