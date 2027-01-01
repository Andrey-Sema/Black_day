class_name StrategicEncounterState
extends RefCounted
## An optional signed turn extension. Only configured hostile pairs can pause the clock.
## Suppression lasts for a single uninterrupted contact, never all future meetings.

const Encounter = preload("res://src/sim/story/strategic_encounter.gd")

const MAX_ENEMIES := 16
const MAX_PURSUIT_DELAY := 7 * 1440
const PURSUIT_PREFIX := "p5_follow_"
const WIRE_BYTES := 3072

var army: String
var enemies := PackedStringArray()
var suppressed := PackedStringArray()
var pending: Dictionary = {}
var resolution: Dictionary = {}
var pursuit_delay: int


static func configure(
	owner: String,
	opponents: PackedStringArray,
	armies: Dictionary[String, StrategicMarch],
	delay: int = 0
) -> StrategicEncounterState:
	if (
		not armies.has(owner)
		or opponents.is_empty()
		or opponents.size() > MAX_ENEMIES
		or delay < 0
		or delay > MAX_PURSUIT_DELAY
	):
		return null
	var sorted := opponents.duplicate()
	sorted.sort()
	for i: int in sorted.size():
		var id := sorted[i]
		if id == owner or not armies.has(id) or (i > 0 and id == sorted[i - 1]):
			return null
	var state := StrategicEncounterState.new()
	state.army = owner
	state.enemies = sorted
	state.pursuit_delay = delay
	return state


func rules() -> Dictionary:
	var result := {"army": army, "enemies": Array(enemies)}
	if pursuit_delay > 0:
		result["pursuit_delay_minutes"] = pursuit_delay
	return result


func write() -> Dictionary:
	var result := rules()
	result["suppressed"] = Array(suppressed)
	result["pending"] = pending.duplicate()
	result["resolution"] = resolution.duplicate()
	return result


static func read(
	map: StrategicRoadMap, raw: Variant, armies: Dictionary[String, StrategicMarch], minute: int
) -> StrategicEncounterState:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() != 5 + int(data.has("pursuit_delay_minutes"))
		or not data.get("army") is String
		or not data.get("enemies") is Array
		or not data.get("suppressed") is Array
		or not data.get("pending") is Dictionary
		or not data.get("resolution") is Dictionary
	):
		return null
	var enemies_raw: Array = data["enemies"]
	var suppressed_raw: Array = data["suppressed"]
	if not _strings(enemies_raw) or not _strings(suppressed_raw):
		return null
	var delay := SquadCommand.read_int(data.get("pursuit_delay_minutes", 0))
	if data.has("pursuit_delay_minutes") and delay <= 0:
		return null
	var state := configure(str(data["army"]), PackedStringArray(enemies_raw), armies, delay)
	if state == null or Array(state.enemies) != enemies_raw:
		return null
	for row: String in PackedStringArray(suppressed_raw):
		if (
			row not in state.enemies
			or (not state.suppressed.is_empty() and row <= state.suppressed[-1])
		):
			return null
		state.suppressed.append(row)
	var contact: Dictionary = data["pending"]
	var resolved: Dictionary = data["resolution"]
	if not state._read_pending(map, contact, minute):
		return null
	if not state._read_resolution(map, resolved, minute):
		return null
	return state


static func _strings(values: Array) -> bool:
	if values.size() > MAX_ENEMIES:
		return false
	for value: Variant in values:
		if not value is String:
			return false
	return true


func _read_pending(map: StrategicRoadMap, contact: Dictionary, minute: int) -> bool:
	if contact.is_empty():
		return true
	var at := SquadCommand.read_int(contact.get("at_half"))
	if (
		contact.size() != 6
		or not contact.get("enemy") is String
		or str(contact["enemy"]) not in enemies
		or str(contact["enemy"]) in suppressed
		or not contact.get("node") is String
		or not contact.get("from") is String
		or not contact.get("to") is String
		or SquadCommand.read_int(contact.get("minute")) != minute
		or at < 0
		or at < minute * 2 - 1
		or at > minute * 2
	):
		return false
	var node := str(contact["node"])
	var from := str(contact["from"])
	var to := str(contact["to"])
	if node.is_empty():
		if map.road_minutes(from, to) <= 0:
			return false
	elif not map.has_node(node) or not from.is_empty() or not to.is_empty() or at % 2 != 0:
		return false
	pending = {
		"enemy": contact["enemy"],
		"minute": minute,
		"at_half": at,
		"node": node,
		"from": from,
		"to": to,
	}
	return true


func _read_resolution(map: StrategicRoadMap, raw: Dictionary, minute: int) -> bool:
	if raw.is_empty():
		return true
	var at := SquadCommand.read_int(raw.get("at_half"))
	if (
		raw.size() != 4
		or not raw.get("enemy") is String
		or str(raw["enemy"]) not in enemies
		or not raw.get("choice") is String
		or not raw.get("argument") is String
		or at < 0
		or at > 2 * minute
	):
		return false
	var argument := str(raw["argument"])
	var allowed := false
	match str(raw["choice"]):
		"bypass":
			allowed = argument.is_empty()
		"withdraw":
			allowed = argument.is_empty() or map.has_node(argument)
		"battle":
			allowed = StoryCatalog.valid_id(argument)
	if not allowed:
		return false
	resolution = {
		"enemy": raw["enemy"],
		"at_half": at,
		"choice": raw["choice"],
		"argument": argument,
	}
	return true


func suppress(enemy: String) -> void:
	if enemy not in suppressed:
		suppressed.append(enemy)
		suppressed.sort()


func resolve(choice: String, argument: String) -> void:
	var enemy := str(pending["enemy"])
	suppress(enemy)
	resolution = {
		"enemy": enemy,
		"at_half": pending["at_half"],
		"choice": choice,
		"argument": argument,
	}
	pending.clear()


func rearm_interrupted(
	map: StrategicRoadMap, armies: Dictionary[String, StrategicMarch], minutes: int
) -> void:
	var kept := PackedStringArray()
	for id: String in suppressed:
		var pair := PackedStringArray([id])
		if Encounter.first(map, armies, army, pair, pair, minutes).is_empty():
			kept.append(id)
	suppressed = kept


func retain_contacts(map: StrategicRoadMap, armies: Dictionary[String, StrategicMarch]) -> void:
	var touching := PackedStringArray()
	for id: String in suppressed:
		if not (
			StrategicEncounter
			. first(map, armies, army, PackedStringArray([id]), PackedStringArray(), 0)
			. is_empty()
		):
			touching.append(id)
	suppressed = touching


## A closed, bypassed contact can witness one actual departure from its origin.
## No authored waypoints beyond the first visible edge are copied into the NPC order.
func witnessed_departure(
	map: StrategicRoadMap, armies: Dictionary[String, StrategicMarch], minute: int
) -> Dictionary:
	if pursuit_delay <= 0 or resolution.get("choice") != "bypass":
		return {}
	var enemy := str(resolution["enemy"])
	if enemy not in suppressed or armies[enemy].moving():
		return {}
	var route := armies[army].departure()
	if route.is_empty() or armies[enemy].position(map).get("node") != route[0]:
		return {}
	return {
		"id": PURSUIT_PREFIX + "%d_%d" % [minute, enemies.find(enemy)],
		"enemy": enemy,
		"minute": minute + pursuit_delay,
		"route": route,
	}
