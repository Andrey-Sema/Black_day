class_name StrategicArmyRoster
extends RefCounted
## Permanent expedition roster. Stable squad IDs outlive one tactical deployment.
## Individual wound dates belong to the strategic calendar, not the local day-1 replay.

const VERSION := 1
const MAX_SQUADS := 128
const MAX_DAY := 2147483647
const MAX_COUNT := 256
const MAX_ID := 9999  # CampaignCodec.valid_battle uses next_id = 10000.
const MAX_WIRE_BYTES := 128 * 1024
const OPTIONS: Array[String] = ["name", "mastery", "aware"]

var _army_id: String
var _day: int
var _next_id: int
var _rows: Array[Dictionary] = []


static func capture(id: String, state: CampaignState, on_day: int) -> StrategicArmyRoster:
	if state == null or state.roster.size() > MAX_SQUADS or on_day < 1 or on_day > MAX_DAY:
		return null
	var rows: Array[Dictionary] = []
	for squad: Dictionary in state.roster:
		var options := {}
		for key: String in OPTIONS:
			if squad.has(key):
				options[key] = squad[key]
		var wounds: Array[int] = []
		for local_day: Variant in squad["wounded"]:
			# A between-days legacy preparation can still carry a wound due today.
			var until := on_day + maxi(1, DataConvert.to_int(local_day) - state.day)
			wounds.append(until)
		wounds.sort()
		(
			rows
			. append(
				{
					"id": squad["id"],
					"kind": squad["kind"],
					"fit": squad["fit"],
					"wounded": wounds,
					"xp": squad.get("xp", 0),
					"gear": squad.get("gear", 0),
					"options": options,
				}
			)
		)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	return read(_envelope(id, on_day, state.next_id, rows))


func army_id() -> String:
	return _army_id


func day() -> int:
	return _day


func squads() -> Array[Dictionary]:
	return _rows.duplicate(true)


func write() -> Dictionary:
	return _envelope(_army_id, _day, _next_id, squads())


func digest_at(when: int) -> String:
	var ready := advance_to(when)
	return JSON.stringify(ready.write()).sha256_text() if ready != null else ""


func advance_to(when: int) -> StrategicArmyRoster:
	if when < _day or when > MAX_DAY:
		return null
	var rows := squads()
	for row: Dictionary in rows:
		var remaining: Array[int] = []
		var fit: int = row["fit"]
		for until: int in row["wounded"]:
			if until <= when:
				fit += 1
			else:
				remaining.append(until)
		row["fit"] = fit
		row["wounded"] = remaining
	return read(_envelope(_army_id, when, _next_id, rows))


## Private projection for a single day. Global dates are not inferred from the local
## timetable. For this operation any withheld soldier stays withheld until settlement.
func project(state: CampaignState, db: GameDB, when: int) -> bool:
	var ready := advance_to(when)
	if ready == null or state == null or db == null or state.phase != CampaignState.Phase.MORNING:
		return false
	var rows: Array[Dictionary] = []
	for row: Dictionary in ready._rows:
		var kind := StringName(str(row["kind"]))
		if not db.has_unit(kind):
			return false
		var def := db.get_unit(kind)
		var fit: int = row["fit"]
		var wounds: Array = row["wounded"]
		if def.civilian or fit + wounds.size() > def.squad_size:
			return false
		var local: Array[int] = []
		local.resize(wounds.size())
		local.fill(state.day + 1)
		var projected := {
			"id": row["id"],
			"kind": row["kind"],
			"fit": fit,
			"wounded": local,
			"xp": row["xp"],
			"gear": row["gear"],
		}
		projected.merge(row["options"] as Dictionary)
		rows.append(projected)
	state.roster = rows
	state.next_id = ready._next_id
	return true


## Only genuine, signed returns may replace an army. Every deployed original has
## a known verdict and every paid recruit has a distinct native slot. Other on-field
## allies are observations, never enlisted. No survivors implies no resurrected squad.
func after_operation(
	result: StoryOperationResult, settled_day: int, recovery_days: int = 2, retreat := false
) -> StrategicArmyRoster:
	if (
		result == null
		or result.request == null
		or result.request.army_id != _army_id
		or not result.matches(result.run_id, result.slot_id, result.request)
		or result.strategic == null
		or settled_day < result.request.day
		or recovery_days < 1
		or recovery_days > 365
		or settled_day > MAX_DAY - recovery_days
		or result.strategic.roster_digest != digest_at(result.request.day)
	):
		return null
	var ready := advance_to(result.request.day)
	if ready == null:
		return null
	var recovery := settled_day + recovery_days
	var facts := (
		StoryOperationRetreat.adjusted_originals(result)
		if retreat
		else result.strategic.originals()
	)
	var originals := ready._original_rows(facts, recovery)
	if originals.is_empty():
		return null
	var rows: Array[Dictionary] = originals["rows"]
	var next_id := ready._next_id
	for fact: Array in result.strategic.paid_recruits():
		if next_id > MAX_ID:
			return null
		var row := {
			"id": next_id,
			"kind": fact[1],
			"fit": 0,
			"wounded": [] as Array[int],
			"xp": 0,
			"gear": 0,
			"options": {},
		}
		# The ID is consumed even if this hire did not make it out.
		next_id += 1
		_apply_fact(row, fact, recovery)
		if row["fit"] > 0 or not (row["wounded"] as Array).is_empty():
			rows.append(row)
	var carried := read(_envelope(_army_id, result.request.day, next_id, rows))
	return carried.advance_to(settled_day) if carried != null else null


func _original_rows(evidence: Dictionary, recovery: int) -> Dictionary:
	var rows: Array[Dictionary] = []
	var used := 0
	for row: Dictionary in _rows:
		var id: int = row["id"]
		var fit: int = row["fit"]
		var fact: Array = evidence.get(id, [])
		if fit > 0:
			if fact.is_empty() or fact[1] != row["kind"] or fact[2] != fit:
				return {}
			_apply_fact(row, fact, recovery)
			used += 1
		elif not fact.is_empty():
			return {}
		if row["fit"] > 0 or not (row["wounded"] as Array).is_empty():
			rows.append(row)
	if used != evidence.size():
		return {}
	return {"rows": rows}


static func _apply_fact(row: Dictionary, fact: Array, recovery: int) -> void:
	row["fit"] = fact[3]
	var dates: Array = row["wounded"]
	for i in DataConvert.to_int(fact[4]) + DataConvert.to_int(fact[5]):
		dates.append(recovery)
	dates.sort()


static func _envelope(id: String, on_day: int, next_id: int, rows: Array[Dictionary]) -> Dictionary:
	return {"v": VERSION, "army": id, "day": on_day, "next_id": next_id, "squads": rows}


static func read(raw: Variant) -> StrategicArmyRoster:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if (
		row.size() != 5
		or _integer(row.get("v")) != VERSION
		or not row.get("army") is String
		or not StoryCatalog.valid_id(str(row["army"]))
		or not row.get("squads") is Array
	):
		return null
	var today := _integer(row.get("day"))
	var next_id := _integer(row.get("next_id"))
	var values: Array = row["squads"]
	if today < 1 or next_id < 1 or next_id > MAX_ID + 1 or values.size() > MAX_SQUADS:
		return null
	var roster := StrategicArmyRoster.new()
	roster._army_id = row["army"]
	roster._day = today
	roster._next_id = next_id
	var last := 0
	for value: Variant in values:
		var squad := _read_squad(value, today)
		if squad.is_empty() or squad["id"] <= last or squad["id"] >= next_id:
			return null
		last = squad["id"]
		roster._rows.append(squad)
	return (
		roster if JSON.stringify(roster.write()).to_utf8_buffer().size() <= MAX_WIRE_BYTES else null
	)


static func _read_squad(raw: Variant, today: int) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	if (
		row.size() != 7
		or not row.get("kind") is String
		or not StoryCatalog.valid_id(str(row["kind"]))
		or not row.get("wounded") is Array
		or not row.get("options") is Dictionary
	):
		return {}
	var id := _integer(row.get("id"))
	var fit := _integer(row.get("fit"))
	var xp := _integer(row.get("xp"))
	var gear := _integer(row.get("gear"))
	var dates: Array = row["wounded"]
	if (
		id < 1
		or id > MAX_ID
		or fit < 0
		or xp < 0
		or xp > HeroProgress.MAX_XP
		or gear < 0
		or gear >= HeroProgress.GEAR_NAMES.size()
		or fit + dates.size() > MAX_COUNT
		or fit + dates.size() == 0
	):
		return {}
	var wounds: Array[int] = []
	var previous := today + 1
	for raw_date: Variant in dates:
		var until := _integer(raw_date)
		if until < previous:
			return {}
		previous = until
		wounds.append(until)
	var options: Dictionary = row["options"]
	if not _valid_options(options):
		return {}
	options = options.duplicate(true)
	if options.has("aware"):
		options["aware"] = _integer(options["aware"])
	return {
		"id": id,
		"kind": row["kind"],
		"fit": fit,
		"wounded": wounds,
		"xp": xp,
		"gear": gear,
		"options": options,
	}


static func _valid_options(values: Dictionary) -> bool:
	for key: Variant in values:
		if key not in OPTIONS:
			return false
		var value: Variant = values[key]
		match key:
			"name":
				if not value is String or (value as String).length() > 100:
					return false
			"mastery":
				if not value is String or str(value) not in HeroProgress.MASTERY_NAMES:
					return false
			"aware":
				if _integer(value) not in [0, 1, 2, 3]:
					return false
	return true


static func _integer(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1


## A selected roster retains the original ID allocator. Nothing outside this
## projection enters the native battle or its risk calculation.
func subset(ids: Array, when: int) -> StrategicArmyRoster:
	var ready := advance_to(when)
	if ready == null:
		return null
	var rows: Array[Dictionary] = []
	for row: Dictionary in ready._rows:
		if row["id"] in ids:
			rows.append(row)
	return (
		read(_envelope(_army_id, when, ready._next_id, rows)) if rows.size() == ids.size() else null
	)


## Replace only the chosen originals. Local hires are reported and paid in the
## native receipt, but leave at the end of this experimental chapter operation.
func after_retinue(
	result: StoryOperationResult,
	plan: Dictionary,
	settled_day: int,
	recovery_days: int,
	retreat: bool
) -> StrategicArmyRoster:
	if (
		plan.is_empty()
		or result == null
		or result.strategic == null
		or result.strategic.plan_digest() != StrategicRetinuePlan.digest(plan)
	):
		return null
	var ready := advance_to(result.request.day)
	var selected := subset(plan["deployed"] as Array, result.request.day)
	if (
		ready == null
		or selected == null
		or result.strategic.roster_digest != selected.digest_at(result.request.day)
	):
		return null
	var facts := (
		StoryOperationRetreat.adjusted_originals(result)
		if retreat
		else result.strategic.originals()
	)
	var originals := selected._original_rows(facts, settled_day + recovery_days)
	if originals.is_empty():
		return null
	var rows: Array[Dictionary] = originals["rows"]
	var experience := result.strategic.experience()
	for row: Dictionary in rows:
		var id: int = row["id"]
		if experience.has(id):
			var xp := DataConvert.to_int(experience[id])
			if xp < DataConvert.to_int(row["xp"]):
				return null
			row["xp"] = xp
	for row: Dictionary in ready._rows:
		if row["id"] not in (plan["deployed"] as Array):
			rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] < b["id"])
	var carried := read(_envelope(_army_id, result.request.day, ready._next_id, rows))
	return carried.advance_to(settled_day) if carried != null else null


func named_squad(id: int, name_text: String) -> StrategicArmyRoster:
	var label := name_text.strip_edges()
	if label.is_empty() or label.length() > 100 or label.contains("\n") or label.contains("\r"):
		return null
	var rows := squads()
	for row: Dictionary in rows:
		if row["id"] == id:
			(row["options"] as Dictionary)["name"] = label
			return read(_envelope(_army_id, _day, _next_id, rows))
	return null
