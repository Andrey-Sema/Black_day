class_name RewardVault
extends RefCounted
## What purchases and rewarded ads gave the player, and the proof that each was given once.
## - Exactly once: a grant is recorded under its claim key (the SHA-256 of a Play purchase
##   token, or the random key of one ad view) in the same atomic write that applies it. A key
##   already in the vault is never granted again: a purchase delivered twice, a restart in the
##   middle of a purchase or a duplicated reward callback changes nothing.
## - The file is signed (Seal) and written through the save journal (SaveJournal): an edited
##   file is refused, an older copy put back loads but turns [member trusted] off.
## - Balances live in GuardedInt: a memory editor cannot find or change them unnoticed.
## - The claim keys are hashes: no purchase token or order id is kept on the device.
## Subscriptions are not handled here yet (MonetizationCatalog refuses them).

enum Claim { GRANTED, DUPLICATE, INVALID, WRITE_FAILED }

const PATH: String = "user://rewards.json"
const VERSION: int = 1
const MAX_BYTES: int = 512 * 1024
## Old ad claims are dropped beyond this many (an ad key never comes back; purchase claims stay).
const MAX_CLAIMS: int = 4000
## Ceiling of a balance and of one grant: no overflow, no absurd amounts.
const MAX_AMOUNT: int = 1000000000
const KINDS: PackedStringArray = ["currency", "item"]
const MAX_ID_LENGTH: int = 100

var path: String = PATH
var journal: String = SaveJournal.PATH
## False when the file was edited, unsigned, or an older copy was put back.
var trusted: bool = true
## Why the vault is not trusted (for the log and bug reports).
var problem: String = ""

var _claims: Dictionary = {}
var _owned: Dictionary = {}
var _balances: Dictionary[String, GuardedInt] = {}
var _counters: Dictionary = {}


## Google Play product ids: lowercase letters, digits, '_' and '.', starting with a letter or
## a digit. The same rule is used for grant and placement ids. (It lives here, not in
## MonetizationCatalog, which uses this class: two scripts using each other leak at exit.)
static func is_valid_id(id: String) -> bool:
	if id.is_empty() or id.length() > MAX_ID_LENGTH:
		return false
	for i in id.length():
		var c := id.unicode_at(i)
		var lower := c >= 97 and c <= 122
		var digit := c >= 48 and c <= 57
		if not (lower or digit or (i > 0 and (c == 95 or c == 46))):
			return false
	return true


## Reads the vault at [param p_path]; a missing file is an empty, trusted vault.
static func open(p_path: String = PATH, p_journal: String = SaveJournal.PATH) -> RewardVault:
	var vault := RewardVault.new()
	vault.path = p_path
	vault.journal = p_journal
	vault.load_file()
	return vault


## The error in a grant description, "" when it is valid.
## A grant is {"kind": "currency", "id": "gems", "amount": 100} or {"kind": "item", "id": "x"}.
static func grant_error(grant: Variant) -> String:
	if not grant is Dictionary:
		return "a grant must be an object"
	var data: Dictionary = grant
	var kind := str(data.get("kind", ""))
	if kind not in KINDS:
		return "grant kind must be one of %s" % ", ".join(KINDS)
	if not is_valid_id(str(data.get("id", ""))):
		return "grant id must be lowercase letters, digits, '_' or '.'"
	if kind == "currency":
		var amount := DataConvert.to_float(data.get("amount"), -1.0)
		if amount != floorf(amount) or amount < 1.0 or amount > MAX_AMOUNT:
			return "currency amount must be a whole number 1..%d" % MAX_AMOUNT
	return ""


func load_file() -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		_refuse("unreadable or too large")
		return
	var text := file.get_as_text()
	file.close()
	var root: Variant = DataConvert.parse_json(text)
	if not root is Dictionary:
		_refuse("not valid JSON")
		return
	var data: Dictionary = root
	var body: Variant = data.get("body")
	if DataConvert.to_int(data.get("version")) != VERSION or not body is Dictionary:
		_refuse("unknown format")
		return
	if not Seal.verify(JSON.stringify(body), data.get("signature")):
		_refuse("signature does not match (edited)")
		return
	_read_body(body as Dictionary)
	if not SaveJournal.is_latest(path, text, journal):
		trusted = false
		problem = "an older copy was put back, or the game did not write it"


## True when [param key] was already granted.
func has_claim(key: String) -> bool:
	return _claims.has(key)


## Grants [param grant] once under [param key] ([param source]: "purchase" or "ad",
## [param item]: the product or placement id). The grant is applied only if the file was
## written: a failed write leaves the vault as it was, and the caller may try again.
## [param counter_id] and [param counter_value] (optional) update a counter in the same
## write, so a reward and its view limit are never saved apart.
func claim(
	key: String,
	source: String,
	item: String,
	grant: Dictionary,
	now_unix: int,
	counter_id: String = "",
	counter_value: Dictionary = {}
) -> Claim:
	if _claims.has(key):
		return Claim.DUPLICATE
	if not _is_key(key) or not grant_error(grant).is_empty() or source.is_empty():
		return Claim.INVALID
	var balances := balances_now()
	var owned := _owned.duplicate()
	var id := str(grant["id"])
	if str(grant["kind"]) == "currency":
		var total := DataConvert.to_int(balances.get(id, 0)) + DataConvert.to_int(grant["amount"])
		if total > MAX_AMOUNT:
			return Claim.INVALID
		balances[id] = total
	else:
		owned[id] = true
	var claims := _claims.duplicate(true)
	claims[key] = {"source": source, "item": item, "at": now_unix}
	_prune(claims)
	var counters := _counters.duplicate(true)
	if not counter_id.is_empty():
		counters[counter_id] = _whole_numbers(counter_value)
	if _write(claims, owned, balances, counters) != OK:
		return Claim.WRITE_FAILED
	_commit(claims, owned, balances, counters)
	return Claim.GRANTED


## True when the player owns [param item] (a non-consumable purchase).
func owns(item: String) -> bool:
	return _owned.has(item)


func balance(kind: String) -> int:
	return _balances[kind].value() if _balances.has(kind) else 0


## Every balance as plain numbers (reads every GuardedInt, so a memory edit is noticed).
func balances_now() -> Dictionary:
	var plain := {}
	for kind: String in _balances:
		plain[kind] = _balances[kind].value()
	return plain


## Takes [param amount] of [param kind]; false (nothing changes) when there is not enough or
## the file could not be written. [param reason] goes to the log.
func spend(kind: String, amount: int, reason: String) -> bool:
	if amount < 1 or balance(kind) < amount:
		return false
	var balances := balances_now()
	balances[kind] = DataConvert.to_int(balances[kind]) - amount
	if _write(_claims, _owned, balances, _counters) != OK:
		Log.error("rewards", "could not save spending %d %s (%s)" % [amount, kind, reason])
		return false
	_commit(_claims, _owned, balances, _counters)
	Log.info("rewards", "spent %d %s for %s" % [amount, kind, reason])
	return true


## A small signed record of whole numbers kept with the rewards (ad view limits);
## {} when unknown.
func counter(id: String) -> Dictionary:
	var value: Variant = _counters.get(id)
	return (value as Dictionary).duplicate() if value is Dictionary else {}


func set_counter(id: String, value: Dictionary) -> Error:
	var counters := _counters.duplicate(true)
	counters[id] = _whole_numbers(value)
	var error := _write(_claims, _owned, balances_now(), counters)
	if error == OK:
		_counters = counters
	return error


## True when a balance was changed in memory behind the vault's back.
func tampered() -> bool:
	for kind: String in _balances:
		_balances[kind].value()
		if _balances[kind].tampered:
			return true
	return false


func claim_count() -> int:
	return _claims.size()


func _read_body(body: Dictionary) -> void:
	var claims: Variant = body.get("claims")
	var owned: Variant = body.get("owned")
	var balances: Variant = body.get("balances")
	var counters: Variant = body.get("counters")
	_claims = claims if claims is Dictionary else {}
	_owned = owned if owned is Dictionary else {}
	_counters = {}
	if counters is Dictionary:
		var stored: Dictionary = counters
		for id: Variant in stored:
			_counters[str(id)] = _whole_numbers(stored[id])
	var plain := {}
	if balances is Dictionary:
		var known: Dictionary = balances
		for kind: Variant in known:
			plain[str(kind)] = clampi(DataConvert.to_int(known[kind]), 0, MAX_AMOUNT)
	_set_balances(plain)


## The file stays where it is (for a bug report) and the vault starts empty and untrusted.
func _refuse(reason: String) -> void:
	trusted = false
	problem = reason
	DirAccess.copy_absolute(
		ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".rejected")
	)


func _prune(claims: Dictionary) -> void:
	if claims.size() <= MAX_CLAIMS:
		return
	var ads: Array = []
	for key: Variant in claims:
		var entry: Variant = claims[key]
		if entry is Dictionary and str((entry as Dictionary).get("source")) == "ad":
			ads.append([DataConvert.to_int((entry as Dictionary).get("at")), str(key)])
	ads.sort()
	var extra := claims.size() - MAX_CLAIMS
	for pair: Variant in ads.slice(0, extra):
		claims.erase((pair as Array)[1])


func _write(
	claims: Dictionary, owned: Dictionary, balances: Dictionary, counters: Dictionary
) -> Error:
	var body := {"claims": claims, "owned": owned, "balances": balances, "counters": counters}
	# Sign what a reader will parse back: JSON.stringify sorts the keys.
	var canonical: Variant = JSON.parse_string(JSON.stringify(body))
	var signature := Seal.signature_of(JSON.stringify(canonical))
	var text := JSON.stringify({"version": VERSION, "body": canonical, "signature": signature})
	if text.length() > MAX_BYTES:
		return ERR_OUT_OF_MEMORY
	return SaveJournal.write(path, text, journal)


func _commit(
	claims: Dictionary, owned: Dictionary, balances: Dictionary, counters: Dictionary
) -> void:
	_claims = claims
	_owned = owned
	_counters = counters
	_set_balances(balances)


func _set_balances(plain: Dictionary) -> void:
	for kind: Variant in plain:
		var id := str(kind)
		if not _balances.has(id):
			_balances[id] = GuardedInt.new(0)
		_balances[id].store(DataConvert.to_int(plain[kind]))


static func _is_key(key: String) -> bool:
	return key.length() == 64 and key.is_valid_hex_number()


## JSON reads every number back as a float: counters hold whole numbers only.
static func _whole_numbers(value: Variant) -> Dictionary:
	var record := {}
	if value is Dictionary:
		var stored: Dictionary = value
		for key: Variant in stored:
			record[str(key)] = DataConvert.to_int(stored[key])
	return record
