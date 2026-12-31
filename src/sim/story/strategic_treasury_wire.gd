class_name StrategicTreasuryWire
extends RefCounted
## Canonical bounded economic wire values. Live operation receipts remain the
## source of evidence; the strategic checkpoint authenticates its applied journal.

const MAX_ACCOUNTS := 128
const MAX_SOURCES := 128
const INDEX_BITS := 7
const INDEX_MASK := (1 << INDEX_BITS) - 1
const MAX_RESOURCES := 8
const MAX_BALANCE := 2000000000
const MAX_FINANCE_ROWS := 256
const SYMBOLS := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
const FINANCE_COUNTS: Array[String] = [
	"gold_open",
	"gold_spent",
	"gold_local_credits",
	"gold_return",
	"powder_open",
	"powder_spent",
	"powder_lost",
	"powder_return",
]


static func id(raw: Variant) -> bool:
	return raw is String and StoryCatalog.valid_id(str(raw))


static func number(raw: Variant) -> int:
	if not (raw is int or raw is float):
		return -1
	return SquadCommand.read_int(raw)


static func amount(raw: Variant, allow_zero: bool = false) -> int:
	var value := number(raw)
	var minimum := 0 if allow_zero else 1
	return value if value >= minimum and value <= MAX_BALANCE else -1


static func amounts(raw: Variant, allow_zero: bool = false) -> Variant:
	if not raw is Dictionary or (raw as Dictionary).size() > MAX_RESOURCES:
		return null
	var checked: Dictionary = {}
	for key: Variant in raw:
		if not id(key):
			return null
		var n := amount(raw[key], allow_zero)
		if n < 0:
			return null
		if n > 0:
			checked[key] = n
	return checked


static func catalog(raw: Variant, opening: bool) -> Variant:
	var limit := MAX_ACCOUNTS if opening else MAX_SOURCES
	if not raw is Dictionary or (raw as Dictionary).size() > limit:
		return null
	if opening and (raw as Dictionary).is_empty():
		return null
	var checked := {}
	for key: Variant in raw:
		if not id(key):
			return null
		var value: Variant = amounts(raw[key], opening)
		if value == null or ((value as Dictionary).is_empty() and not opening):
			return null
		checked[key] = value
	return checked


## Two seven-bit indices encoded in three six-bit characters.
static func encode_pair(source: int, account: int) -> String:
	var packed := (source << INDEX_BITS) | account
	return SYMBOLS[packed >> 12] + SYMBOLS[(packed >> 6) & 63] + SYMBOLS[packed & 63]


static func decode_pair(packed: String, offset: int) -> Vector2i:
	var a := SYMBOLS.find(packed[offset])
	var b := SYMBOLS.find(packed[offset + 1])
	var c := SYMBOLS.find(packed[offset + 2])
	if a < 0 or b < 0 or c < 0 or a > 3:
		return Vector2i(-1, -1)
	var n := (a << 12) | (b << 6) | c
	return Vector2i(n >> INDEX_BITS, n & INDEX_MASK)


static func finance(raw: Variant) -> Variant:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if data.size() != FINANCE_COUNTS.size() + 1:
		return null
	var value: Dictionary = {}
	for key: String in FINANCE_COUNTS:
		var n := amount(data.get(key), true)
		if n < 0:
			return null
		value[key] = n
	if not data.get("gold_rows") is Array or (data["gold_rows"] as Array).size() > MAX_FINANCE_ROWS:
		return null
	var rows: Array = []
	var credits := 0
	var spent := 0
	for entry: Variant in data["gold_rows"]:
		if not entry is Array:
			return null
		var row: Array = entry
		if row.size() != 3 or not id(row[1]):
			return null
		var day := number(row[0])
		var signed_amount := number(row[2])
		# Reject nonnumbers before read_int's sentinel can be mistaken for a debit.
		if (
			day < 1
			or not _signed_amount(row[2], signed_amount)
			or absi(signed_amount) > MAX_BALANCE
		):
			return null
		credits += maxi(0, signed_amount)
		spent += maxi(0, -signed_amount)
		rows.append([day, row[1], signed_amount])
	if (
		credits != value["gold_local_credits"]
		or spent != value["gold_spent"]
		or value["gold_open"] != value["gold_spent"] + value["gold_return"]
		or (
			value["powder_open"]
			!= value["powder_spent"] + value["powder_lost"] + value["powder_return"]
		)
	):
		return null
	value["gold_rows"] = rows
	return value


## What a finished battle did with its reserve, or null. Income of a sort the treasury has not
## been told about refuses the whole verdict.
static func settlement(raw: Variant, reserve: Dictionary, known: Array[String]) -> Variant:
	var evidence: Variant = finance(raw)
	if (
		evidence == null
		or evidence["gold_open"] != reserve.get("gold", 0)
		or evidence["powder_open"] != reserve.get("powder", 0)
	):
		return null
	for entry: Array in evidence["gold_rows"]:
		if entry[2] > 0 and entry[1] not in known:
			return null
	return evidence


## Percents of [param known] sorts of battle income, 1 to 100.
static func shares(raw: Dictionary, known: Array[String]) -> Variant:
	var checked := {}
	for reason: Variant in raw:
		var percent := number(raw[reason])
		if not reason is String or reason not in known or percent < 1 or percent > 100:
			return null
		checked[reason] = percent
	return checked


## Each entry is rounded down, so a battle never pays out more than it earned.
static func shared(evidence: Dictionary, percents: Dictionary) -> int:
	var sum := 0
	for entry: Array in evidence["gold_rows"]:
		var earned: int = maxi(0, number(entry[2]))
		var percent: int = percents.get(entry[1], 0)
		sum += earned * percent / 100
	return sum


static func _signed_amount(raw: Variant, checked: int) -> bool:
	return (raw is int or raw is float) and raw == checked


static func credit(balance: Dictionary, quantities: Dictionary, multiplier: int) -> bool:
	for key: String in quantities:
		var n: int = balance.get(key, 0) + multiplier * quantities[key]
		if n < 0 or n > MAX_BALANCE:
			return false
		if n == 0:
			balance.erase(key)
		else:
			balance[key] = n
	return balance.size() <= MAX_RESOURCES


static func digest(raw: Variant) -> bool:
	if not raw is String or str(raw).length() != 64:
		return false
	for character: String in raw:
		if character not in "0123456789abcdef":
			return false
	return true
