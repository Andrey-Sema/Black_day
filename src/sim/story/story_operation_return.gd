class_name StoryOperationReturn
extends RefCounted
## Capped, exact, role-aware facts nested inside the signed operation result.
## Only the live original army has stable IDs; all other teams are not a grant.

const VERSION := 1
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


func write() -> Dictionary:
	return {
		"v": VERSION,
		"roster": roster_digest,
		"finance": funding_evidence(),
		"squads": _squads.duplicate(true),
	}


static func read(raw: Variant) -> StoryOperationReturn:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if (
		row.size() != 4
		or _amount(row.get("v")) != VERSION
		or not valid_digest(row.get("roster"))
		or not row.get("squads") is Array
	):
		return null
	var facts: Array = row["squads"]
	var finance := _funding(row.get("finance"))
	if facts.size() > MAX_SQUADS or finance.is_empty():
		return null
	var result := StoryOperationReturn.new()
	result.roster_digest = row["roster"]
	result._finance = finance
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
	if not _paid_rows_match(finance["gold_rows"] as Array, hires):
		return null
	return (
		result if JSON.stringify(result.write()).to_utf8_buffer().size() <= MAX_WIRE_BYTES else null
	)


static func _funding(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var values: Dictionary = raw
	if values.size() != AMOUNTS.size() + 1 or not values.get("gold_rows") is Array:
		return {}
	var funding := {}
	for key: String in AMOUNTS:
		var amount := _amount(values.get(key))
		if amount < 0:
			return {}
		funding[key] = amount
	var rows := _gold_rows(values["gold_rows"] as Array)
	if rows.is_empty() or not _conserves(funding, rows):
		return {}
	funding["gold_rows"] = rows["rows"]
	return funding


static func _conserves(out: Dictionary, book: Dictionary) -> bool:
	return (
		out["gold_spent"] == book["spent"]
		and out["gold_local_credits"] == book["credit"]
		and out["gold_open"] == out["gold_return"] + out["gold_spent"]
		and (out["powder_open"] == out["powder_spent"] + out["powder_lost"] + out["powder_return"])
	)


static func _gold_rows(rows: Array) -> Dictionary:
	if rows.size() > MAX_GOLD_ROWS:
		return {}
	var copy: Array[Array] = []
	var spent := 0
	var credit := 0
	for value: Variant in rows:
		if not value is Array:
			return {}
		var r: Array = value
		if r.size() != 3 or _amount(r[0]) != 1 or not r[1] is String:
			return {}
		var reason: String = r[1]
		var value_amount: Variant = r[2]
		if not (value_amount is int or value_amount is float):
			return {}
		var amount := SquadCommand.read_int(value_amount, -2147483648)
		if (
			not StoryCatalog.valid_id(reason)
			or reason in CampaignLedger.OPENINGS
			or amount == -2147483648
			or (amount < 0 and reason not in ["hire", "build", "engines"])
		):
			return {}
		credit += maxi(0, amount)
		spent += maxi(0, -amount)
		copy.append([1, reason, amount])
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
