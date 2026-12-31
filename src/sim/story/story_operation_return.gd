class_name StoryOperationReturn
extends RefCounted
## Capped, exact, role-aware facts nested inside the signed operation result.
## Only the live original army has stable IDs; all other teams are not a grant.

const VERSION := 1
const MULTIDAY_VERSION := 2
const RETINUE_VERSION := 3
const RETINUE_MULTIDAY_VERSION := 4
const MAX_GOLD_ROWS := 128
const MAX_SQUADS := 192
const MAX_WIRE_BYTES := 16 * 1024
const AMOUNTS: Array[String] = [
	"gold_open",
	"gold_spent",
	"gold_local_credits",
	"gold_return",
	"powder_open",
	"powder_spent",
	"powder_lost",
	"powder_return",
]

var roster_digest: String
var _finance: Dictionary
var _squads: Array[Array] = []
var _calendar: Dictionary = {}
var _plan_digest: String = ""
var _experience: Array[Array] = []


func funding_evidence() -> Dictionary:
	return _finance.duplicate(true)


func originals() -> Dictionary:
	var rows := {}
	for squad: Array in _squads:
		if squad[0] > 0:
			rows[squad[0]] = squad.duplicate()
	return rows


func paid_recruits() -> Array[Array]:
	var rows: Array[Array] = []
	for squad: Array in _squads:
		if squad[8] > 0:
			rows.append(squad.duplicate())
	return rows


func allied_support() -> Array[Array]:
	var rows: Array[Array] = []
	for squad: Array in _squads:
		if squad[0] == 0 and squad[8] == 0:
			rows.append(squad.duplicate())
	return rows


func multiday() -> bool:
	return not _calendar.is_empty()


func elapsed_ticks() -> int:
	var elapsed := 0
	for row: Array in _calendar.get("proofs", []):
		elapsed += DataConvert.to_int(row[1])
	return elapsed


func completed_days() -> int:
	return (_calendar.get("proofs", []) as Array).size() if multiday() else 1


func authored_days() -> int:
	return DataConvert.to_int(_calendar.get("duration", 1))


func final_proof() -> String:
	var rows: Array = _calendar.get("proofs", [])
	return str(rows[-1][2]) if not rows.is_empty() else ""


func plan_digest() -> String:
	return _plan_digest


func experience() -> Dictionary:
	var result := {}
	for row: Array in _experience:
		result[row[0]] = row[1]
	return result


func write() -> Dictionary:
	var version := MULTIDAY_VERSION if multiday() else VERSION
	if not _plan_digest.is_empty():
		version = RETINUE_MULTIDAY_VERSION if multiday() else RETINUE_VERSION
	var data := {
		"v": version,
		"roster": roster_digest,
		"finance": funding_evidence(),
		"squads": _squads.duplicate(true),
	}
	if multiday():
		data["calendar"] = _calendar.duplicate(true)
	if not _plan_digest.is_empty():
		data["plan"] = _plan_digest
		data["experience"] = _experience.duplicate(true)
	return data


static func read(raw: Variant) -> StoryOperationReturn:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	var version := _amount(row.get("v"))
	var many := version in [MULTIDAY_VERSION, RETINUE_MULTIDAY_VERSION]
	var retinue := version in [RETINUE_VERSION, RETINUE_MULTIDAY_VERSION]
	if (
		row.size() != 4 + int(many) + 2 * int(retinue)
		or version not in [VERSION, MULTIDAY_VERSION, RETINUE_VERSION, RETINUE_MULTIDAY_VERSION]
		or not valid_digest(row.get("roster"))
		or not row.get("squads") is Array
	):
		return null
	var calendar := _read_calendar(row.get("calendar")) if many else {}
	if many and calendar.is_empty():
		return null
	var facts: Array = row["squads"]
	var finance := _funding(row.get("finance"), DataConvert.to_int(calendar.get("duration"), 1))
	if facts.size() > MAX_SQUADS or finance.is_empty():
		return null
	var result := StoryOperationReturn.new()
	result.roster_digest = row["roster"]
	result._finance = finance
	result._calendar = calendar
	var previous := 0
	var stable := {}
	var hires: Array[int] = []
	for value: Variant in facts:
		var fact := _squad(value, previous)
		if fact.is_empty() or (fact[0] > 0 and stable.has(fact[0])):
			return null
		if fact[0] > 0:
			stable[fact[0]] = true
		if fact[8] > 0:
			hires.append(fact[8])
		previous = fact[7]
		result._squads.append(fact)
	if (
		(many and not hires.is_empty())
		or (not many and not _paid_rows_match(finance["gold_rows"] as Array, hires))
	):
		return null
	if retinue:
		if not valid_digest(row.get("plan")):
			return null
		result._plan_digest = row["plan"]
		var xp: Variant = experience_rows(row.get("experience"), result.originals())
		if xp == null:
			return null
		result._experience.assign(xp as Array)
	return (
		result if JSON.stringify(result.write()).to_utf8_buffer().size() <= MAX_WIRE_BYTES else null
	)


static func _read_calendar(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var body: Dictionary = raw
	var duration := _amount(body.get("duration"))
	if (
		body.size() != 4
		or duration < 2
		or duration > StoryCatalog.MAX_DAYS
		or not valid_digest(body.get("digest"))
		or not valid_digest(body.get("prefix"))
		or not body.get("proofs") is Array
	):
		return {}
	var proofs: Array = body["proofs"]
	if proofs.is_empty() or proofs.size() > duration:
		return {}
	var result: Array[Array] = []
	for i in proofs.size():
		var value: Variant = proofs[i]
		if not value is Array or (value as Array).size() != 3:
			return {}
		var row: Array = value
		var tick := _amount(row[1])
		if _amount(row[0]) != i + 1 or tick < 0 or not row[2] is String:
			return {}
		if tick == 0:
			if row[2] != "" or i == 0 or i == proofs.size() - 1:
				return {}
		elif (
			not StoryOperationResult.valid_proof(str(row[2]))
			or not str(row[2]).begins_with("defense-v")
		):
			return {}
		result.append([i + 1, tick, row[2]])
	return {
		"duration": duration, "proofs": result, "digest": body["digest"], "prefix": body["prefix"]
	}


static func _funding(raw: Variant, duration: int = 1) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var values: Dictionary = raw
	if (
		values.size() != AMOUNTS.size() + 1 + int(duration > 1)
		or not values.get("gold_rows") is Array
	):
		return {}
	var funding := {}
	for key: String in AMOUNTS:
		var amount := _amount(values.get(key))
		if amount < 0:
			return {}
		funding[key] = amount
	if duration > 1:
		var local := _amount(values.get("gold_local_spent"))
		if local < 0:
			return {}
		funding["gold_local_spent"] = local
	var rows := _gold_rows(values["gold_rows"] as Array, duration)
	if rows.is_empty() or not _conserves(funding, rows):
		return {}
	funding["gold_rows"] = rows["rows"]
	return funding


static func _conserves(out: Dictionary, book: Dictionary) -> bool:
	return (
		(
			DataConvert.to_int(out["gold_spent"]) + DataConvert.to_int(out.get("gold_local_spent"))
			== book["spent"]
		)
		and (
			DataConvert.to_int(out.get("gold_local_spent"))
			<= DataConvert.to_int(out["gold_local_credits"])
		)
		and (DataConvert.to_int(out.get("gold_local_spent")) == 0 or out["gold_return"] == 0)
		and out["gold_local_credits"] == book["credit"]
		and out["gold_open"] == out["gold_return"] + out["gold_spent"]
		and (out["powder_open"] == out["powder_spent"] + out["powder_lost"] + out["powder_return"])
	)


static func _gold_rows(rows: Array, duration: int = 1) -> Dictionary:
	if rows.size() > MAX_GOLD_ROWS:
		return {}
	var copy: Array[Array] = []
	var spent := 0
	var credit := 0
	var previous := 1
	for value: Variant in rows:
		if not value is Array:
			return {}
		var r: Array = value
		if r.size() != 3 or not r[1] is String:
			return {}
		var day := _amount(r[0])
		if day < previous or day > duration:
			return {}
		previous = day
		var reason: String = r[1]
		var value_amount: Variant = r[2]
		if not (value_amount is int or value_amount is float):
			return {}
		var amount := SquadCommand.read_int(value_amount, -2147483648)
		if (
			not StoryCatalog.valid_id(reason)
			or reason in CampaignLedger.OPENINGS
			or amount == -2147483648
			or (
				amount < 0
				and (
					reason
					not in (
						["hire", "build", "engines"] if duration == 1 else CampaignLedger.SPENDING
					)
				)
			)
		):
			return {}
		credit += maxi(0, amount)
		spent += maxi(0, -amount)
		copy.append([day, reason, amount])
	return {"spent": spent, "credit": credit, "rows": copy}


## [stable id or 0, kind, slots, fit, injured, escaped, lost, native id, paid gold].
static func _squad(raw: Variant, previous: int) -> Array:
	if not raw is Array:
		return []
	var row: Array = raw
	if row.size() != 9 or not row[1] is String or not StoryCatalog.valid_id(str(row[1])):
		return []
	var copy := row.duplicate()
	for i: int in [0, 2, 3, 4, 5, 6, 7, 8]:
		var amount := _amount(row[i])
		if amount < 0:
			return []
		copy[i] = amount
	if (
		copy[0] > StrategicArmyRoster.MAX_ID
		or copy[2] < 1
		or copy[2] > StrategicArmyRoster.MAX_COUNT
		or copy[2] != copy[3] + copy[4] + copy[5] + copy[6]
		or copy[7] <= previous
		or (copy[0] > 0 and copy[8] > 0)
	):
		return []
	return copy


static func _paid_rows_match(entries: Array, prices: Array[int]) -> bool:
	var actual: Array[int] = []
	for entry: Array in entries:
		if entry[1] == "hire" and entry[2] < 0:
			actual.append(-entry[2])
	return actual == prices


static func valid_digest(value: Variant) -> bool:
	if not value is String or (value as String).length() != 64:
		return false
	for digit: String in value:
		if digit not in "0123456789abcdef":
			return false
	return true


static func _amount(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1


## Exact observations for every original who returned alive; no paid/ally XP.
static func experience_rows(raw: Variant, original_facts: Dictionary) -> Variant:
	if not raw is Array or (raw as Array).size() > MAX_SQUADS:
		return null
	var required := {}
	for id: int in original_facts:
		var fact: Array = original_facts[id]
		if (
			DataConvert.to_int(fact[3]) + DataConvert.to_int(fact[4]) + DataConvert.to_int(fact[5])
			> 0
		):
			required[id] = true
	var out: Array[Array] = []
	var last := 0
	for value: Variant in raw as Array:
		if not value is Array or (value as Array).size() != 2:
			return null
		var row: Array = value
		var id := _amount(row[0])
		var xp := _amount(row[1])
		if id <= last or not required.has(id) or xp < 0 or xp > HeroProgress.MAX_XP:
			return null
		last = id
		required.erase(id)
		out.append([id, xp])
	return out if required.is_empty() else null
