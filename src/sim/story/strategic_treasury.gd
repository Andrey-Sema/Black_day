# gdlint: disable=max-file-lines,max-returns
class_name StrategicTreasury
extends RefCounted
## One strategic authority for all balances, including materials stored in separate
## holdings. A battle's budget is taken out of these balances before launch.
## This is an isolated map-time layer, never called by the native battle tick.

const VERSION := 1
const SEGMENT_ROWS := 64
const MAX_ROWS := 16384
const MAX_BYTES := 384 * 1024
const MAX_ACTIVE := 8
const TERMINAL_BYTES := 16 * 1024
const MAX_DAY := 1000000
const Wire = preload("res://src/sim/story/strategic_treasury_wire.gd")

var _opening: Dictionary = {}
var _balances: Dictionary = {}
var _rules: Dictionary = {}
var _local_only: Array[String] = []
var _sources: Array[String] = []
var _accounts: Array[String] = []
var _dawn_patterns: Array[String] = []
var _known_patterns: Dictionary[String, int] = {}
var _start_day: int
var _last_dawn: int
var _segments: Array[Array] = []
var _rows: int
var _bytes: int
var _active: Dictionary = {}
var _status: Dictionary = {}
var _transferred: Dictionary = {}
var _base_spent: Dictionary = {}
var _transfer_patterns: Array[Array] = []
var _known_transfers: Dictionary[String, int] = {}


static func start(
	opening: Dictionary, rules: Dictionary = {}, start_day: int = 1, local_only: Array = []
) -> StrategicTreasury:
	var checked_opening: Variant = Wire.catalog(opening, true)
	var checked_rules: Variant = Wire.catalog(rules, false)
	if (
		checked_opening == null
		or checked_rules == null
		or start_day < 1
		or start_day > MAX_DAY
		or local_only.size() > Wire.MAX_ACCOUNTS
	):
		return null
	var ledger := StrategicTreasury.new()
	ledger._opening = checked_opening
	ledger._balances = ledger._opening.duplicate(true)
	ledger._rules = checked_rules
	for reason: Variant in local_only:
		if not Wire.id(reason) or reason in ledger._local_only:
			return null
		ledger._local_only.append(reason)
	ledger._local_only.sort()
	ledger._accounts.assign(ledger._opening.keys())
	ledger._accounts.sort()
	ledger._sources.assign(ledger._rules.keys())
	ledger._sources.sort()
	ledger._start_day = start_day
	ledger._last_dawn = start_day
	ledger._bytes = JSON.stringify(ledger._envelope()).to_utf8_buffer().size()
	return ledger


func last_dawn() -> int:
	return _last_dawn


func has_account(account: String) -> bool:
	return _balances.has(account)


func income_rules() -> Dictionary:
	return _rules.duplicate(true)


func local_only_credit_reasons() -> Array[String]:
	return _local_only.duplicate()


func balance(account: String, resource: String = "gold") -> int:
	if not _balances.has(account):
		return 0
	var balances: Dictionary = _balances[account]
	return balances.get(resource, 0)


func active_count() -> int:
	return _active.size()


func operation_status(operation_id: String) -> String:
	return _status.get(operation_id, "")


func reservation(operation_id: String) -> Dictionary:
	var row: Dictionary = _active.get(operation_id, {})
	return row.duplicate(true)


func post_dawn(day: int, grants: Array) -> bool:
	if grants.size() > _sources.size():
		return false
	var choices: Dictionary = {}
	for raw: Variant in grants:
		if not raw is Dictionary:
			return false
		var grant: Dictionary = raw
		if (
			grant.size() != 3
			or not Wire.id(grant.get("source"))
			or not Wire.id(grant.get("account"))
		):
			return false
		var source: String = grant["source"]
		var account: String = grant["account"]
		var quantities: Variant = Wire.amounts(grant.get("amounts"))
		if (
			not _rules.has(source)
			or not _balances.has(account)
			or choices.has(source)
			or quantities == null
			or quantities != _rules[source]
		):
			return false
		choices[source] = account
	var packed := ""
	for i in _sources.size():
		var source := _sources[i]
		if choices.has(source):
			packed += Wire.encode_pair(i, _accounts.find(choices[source]))
	return _apply(["d", day, _known_patterns.get(packed, packed)])


func transfer(identifier: String, source: String, target: String, quantities: Dictionary) -> bool:
	return _transfer(["t", identifier, source, target, quantities], true)


## Convenience for the case where all battle supplies are already with one account.
func reserve(
	request: StoryOperationRequest,
	account: String,
	quantities: Dictionary,
	run: String,
	slot: String
) -> bool:
	if not has_account(account):
		return false
	var accounts := {}
	for resource: Variant in quantities:
		accounts[resource] = account
	return reserve_from(request, accounts, quantities, run, slot)


## Backing accounts are chosen by the coordinator using actor and location rights.
## Gold and powder are allowed to come from different accounts and go back there.
func reserve_from(
	request: StoryOperationRequest,
	accounts: Dictionary,
	quantities: Dictionary,
	run: String,
	slot: String
) -> bool:
	if request == null:
		return false
	return _apply(["r", run, slot, request.write(), accounts, quantities])


func cancel(receipt: StoryOperationCancellation) -> bool:
	if receipt == null or receipt.request == null:
		return false
	var operation_id := receipt.request.operation_id
	var binding := reservation(operation_id)
	if (
		binding.is_empty()
		or not receipt.matches(
			str(binding["run"]),
			str(binding["slot"]),
			StoryOperationRequest.read(binding["request"])
		)
	):
		return false
	return _apply(["c", operation_id, receipt.proof, str(receipt.write()["signature"])])


func settle(result: StoryOperationResult, retreat := false) -> bool:
	if result == null or result.request == null:
		return false
	var operation_id := result.request.operation_id
	var binding := reservation(operation_id)
	if (
		binding.is_empty()
		or not result.matches(
			str(binding["run"]),
			str(binding["slot"]),
			StoryOperationRequest.read(binding["request"])
		)
	):
		return false
	# Reopen the typed receipt rather than trusting separately supplied evidence.
	var checked := StoryOperationResult.read(result.write())
	if checked == null or not checked.has_method("funding_evidence"):
		return false
	var evidence: Variant = checked.call("funding_evidence")
	if retreat and StoryOperationRetreat.quote(checked).is_empty():
		return false
	return _apply(
		[
			"x" if retreat else "s",
			operation_id,
			result.proof,
			str(result.write()["signature"]),
			evidence
		]
	)


## Scope history is strictly additive within a slot; no re-opening balances.
func continues_from(previous: StrategicTreasury) -> bool:
	if (
		previous == null
		or _opening != previous._opening
		or _rules != previous._rules
		or _local_only != previous._local_only
		or _start_day != previous._start_day
		or _rows < previous._rows
	):
		return false
	for i in previous._segments.size():
		var rows: Array = previous._segments[i]
		if rows != _segments[i].slice(0, rows.size()):
			return false
	return true


func write() -> Dictionary:
	return _envelope().duplicate(true)


func _envelope() -> Dictionary:
	return {
		"version": VERSION,
		"seed_balances": _opening,
		"income_rules": _rules,
		"local_only_credits": _local_only,
		"start_day": _start_day,
		"segments": _segments,
	}


static func read(raw: Variant) -> StrategicTreasury:
	if not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() != 6
		or Wire.number(data.get("version")) != VERSION
		or not data.get("seed_balances") is Dictionary
		or not data.get("income_rules") is Dictionary
		or not data.get("local_only_credits") is Array
		or not data.get("segments") is Array
		or (data["segments"] as Array).size() > MAX_ROWS / SEGMENT_ROWS
	):
		return null
	# The signed transport already bounds bytes. Check our own quota on canonical
	# rows below: Godot's decoded integral floats are not larger counter values.
	var ledger := start(
		data["seed_balances"] as Dictionary,
		data["income_rules"] as Dictionary,
		Wire.number(data.get("start_day")),
		data["local_only_credits"] as Array,
	)
	if ledger == null:
		return null
	var segments: Array = data["segments"]
	for i in segments.size():
		if not _read_segment(ledger, segments[i], i == segments.size() - 1):
			return null
	return ledger


static func _read_segment(ledger: StrategicTreasury, raw: Variant, last: bool) -> bool:
	if not raw is Array:
		return false
	var segment: Array = raw
	if (
		segment.is_empty()
		or segment.size() > SEGMENT_ROWS
		or (not last and segment.size() != SEGMENT_ROWS)
	):
		return false
	for row: Variant in segment:
		if not row is Array or not ledger._apply(row as Array):
			return false
	return true


func _apply(row: Array) -> bool:
	if row.is_empty() or not row[0] is String or _rows >= MAX_ROWS:
		return false
	match row[0]:
		"d":
			return _dawn(row)
		"t":
			return _transfer(row)
		"r":
			return _reserve(row)
		"b":
			return _base_spend(row)
		"c", "s", "x":
			return _terminal(row)
	return false


func _dawn(row: Array) -> bool:
	if row.size() != 3 or Wire.number(row[1]) != _last_dawn + 1 or _last_dawn >= MAX_DAY:
		return false
	var pattern: Variant = _dawn_pattern(row[2])
	if pattern == null:
		return false
	var packed: String = pattern
	var stored: Variant = Wire.number(row[2]) if not row[2] is String else packed
	var changed: Variant = _dawn_changes(packed)
	if changed == null or not _append(["d", _last_dawn + 1, stored], active_count()):
		return false
	if stored is String:
		_known_patterns[packed] = _dawn_patterns.size()
		_dawn_patterns.append(packed)
	_last_dawn += 1
	_commit(changed as Dictionary)
	return true


## Intern receiver sets instead of storing the same 80 transfers every dawn. Each
## day still has one row; its indexed set names each immutable source and receiver.
func _dawn_pattern(raw: Variant) -> Variant:
	if raw is String:
		var packed: String = raw
		if not _known_patterns.has(packed):
			return packed
		return null
	var i := Wire.number(raw)
	return _dawn_patterns[i] if i >= 0 and i < _dawn_patterns.size() else null


func _dawn_changes(packed: String) -> Variant:
	if packed.length() % 3 != 0 or packed.length() > 3 * _sources.size():
		return null
	var changed: Dictionary = {}
	var previous := -1
	for i in range(0, packed.length(), 3):
		var pair := Wire.decode_pair(packed, i)
		var source := pair.x
		var recipient := pair.y
		if (
			source <= previous
			or source >= _sources.size()
			or recipient < 0
			or recipient >= _accounts.size()
		):
			return null
		var id: String = _accounts[recipient]
		var current: Dictionary = changed[id] if changed.has(id) else _balance_copy(id)
		if not Wire.credit(current, _rules[_sources[source]] as Dictionary, 1):
			return null
		changed[id] = current
		previous = source
	for account: String in changed:
		if not _fits_with_reservations(account, changed[account] as Dictionary):
			return null
	return changed


func _transfer(row: Array, compact: bool = false) -> bool:
	var short := row.size() == 3
	if short:
		var i := Wire.number(row[2])
		if i < 0 or i >= _transfer_patterns.size():
			return false
		row = row.slice(0, 2) + _transfer_patterns[i]
	if row.size() != 5:
		return false
	var tx: Variant = row[1]
	var source: Variant = row[2]
	var target: Variant = row[3]
	if (
		not Wire.id(tx)
		or _transferred.has(tx)
		or not Wire.id(source)
		or not Wire.id(target)
		or source == target
		or not _balances.has(source)
		or not _balances.has(target)
	):
		return false
	var quantities: Variant = Wire.amounts(row[4])
	if quantities == null or (quantities as Dictionary).is_empty():
		return false
	var pattern := [source, target, quantities]
	var key := JSON.stringify(pattern)
	var index: int = _known_transfers.get(key, -1)
	var stored := ["t", tx, index] if index >= 0 and (compact or short) else ["t", tx] + pattern
	var debit: Dictionary = _balance_copy(str(source))
	var credit: Dictionary = _balance_copy(str(target))
	if (
		not Wire.credit(debit, quantities as Dictionary, -1)
		or not Wire.credit(credit, quantities as Dictionary, 1)
		or not _fits_with_reservations(str(target), credit)
		or not _append(stored, active_count())
	):
		return false
	_balances[source] = debit
	_balances[target] = credit
	_transferred[tx] = true
	if index < 0:
		_known_transfers[key] = _transfer_patterns.size()
		_transfer_patterns.append(pattern)
	return true


func _reserve(row: Array) -> bool:
	if (
		row.size() != 6
		or active_count() >= MAX_ACTIVE
		or not Wire.id(row[1])
		or not Wire.id(row[2])
		or not row[4] is Dictionary
		or not row[5] is Dictionary
	):
		return false
	var request := StoryOperationRequest.read(row[3])
	if (
		request == null
		or _status.has(request.operation_id)
		or request.day != _last_dawn
		or _army_reserved(request.army_id)
	):
		return false
	var supplied: Dictionary = row[5]
	var quantities: Variant = Wire.amounts(supplied, true)
	var accounts: Variant = _backing_accounts(row[4] as Dictionary, supplied)
	if quantities == null or accounts == null:
		return false
	var changes: Variant = _funding_changes(accounts as Dictionary, quantities as Dictionary, -1)
	var request_wire := request.write()
	if (
		changes == null
		or not _append(
			["r", row[1], row[2], request_wire, accounts, quantities], active_count() + 1
		)
	):
		return false
	_commit(changes as Dictionary)
	_active[request.operation_id] = {
		"run": row[1],
		"slot": row[2],
		"request": request_wire,
		"accounts": accounts,
		"amounts": quantities,
	}
	_status[request.operation_id] = "reserved"
	return true


func _backing_accounts(raw: Dictionary, supplied: Dictionary) -> Variant:
	var accounts := {}
	for resource: Variant in raw:
		if (
			not supplied.has(resource)
			or not Wire.id(raw[resource])
			or not _balances.has(raw[resource])
		):
			return null
	for resource: Variant in supplied:
		if not resource is String or resource not in ["gold", "powder"]:
			return null
		if Wire.number(supplied[resource]) > 0:
			if not raw.has(resource):
				return null
			accounts[resource] = raw[resource]
	return accounts


func _funding_changes(
	accounts: Dictionary, quantities: Dictionary, multiplier: int, except_id: String = ""
) -> Variant:
	var changed := {}
	for resource: String in quantities:
		var account: String = accounts[resource]
		var values: Dictionary = (
			changed[account] if changed.has(account) else _balance_copy(account)
		)
		if not Wire.credit(values, {resource: quantities[resource]}, multiplier):
			return null
		changed[account] = values
	if multiplier > 0:
		for account: String in changed:
			if not _fits_with_reservations(account, changed[account] as Dictionary, except_id):
				return null
	return changed


func _army_reserved(army_id: String) -> bool:
	for value: Dictionary in _active.values():
		var other: Dictionary = value["request"]
		if other["army_id"] == army_id:
			return true
	return false


func _terminal(row: Array) -> bool:
	var retreated: bool = row[0] == "x"
	var settled: bool = row[0] == "s" or retreated
	if (
		row.size() != 4 + int(settled)
		or not Wire.id(row[1])
		or not _active.has(row[1])
		or not row[2] is String
		or not StoryOperationResult.valid_proof(str(row[2]))
		or not Wire.digest(row[3])
	):
		return false
	var id: String = row[1]
	var binding: Dictionary = _active[id]
	var original: Dictionary = binding["amounts"]
	var returned: Dictionary = original
	var normalized := [row[0], id, row[2], row[3]]
	if settled:
		var evidence: Variant = _settlement_evidence(row[4], original)
		if evidence == null:
			return false
		returned = Wire.amounts(
			{"gold": evidence["gold_return"], "powder": evidence["powder_return"]}, true
		)
		if retreated:
			var gold := mini(
				DataConvert.to_int(evidence["gold_return"]),
				DataConvert.to_int(evidence["gold_open"]) >> 1
			)
			var powder := mini(
				DataConvert.to_int(evidence["powder_return"]),
				DataConvert.to_int(evidence["powder_open"]) >> 1
			)
			returned = Wire.amounts({"gold": gold, "powder": powder}, true)
		normalized.append(evidence)
	var changed: Variant = _funding_changes(binding["accounts"] as Dictionary, returned, 1, id)
	if changed == null:
		return false
	# A well-formed receipt always fits the terminal capacity held at admission.
	if JSON.stringify(normalized).to_utf8_buffer().size() + 3 > TERMINAL_BYTES:
		return false
	if not _append(normalized, active_count() - 1):
		return false
	_commit(changed as Dictionary)
	_active.erase(id)
	_status[id] = "retreated" if retreated else ("settled" if settled else "cancelled")
	return true


func _settlement_evidence(raw: Variant, original: Dictionary) -> Variant:
	var evidence: Variant = Wire.finance(raw)
	if (
		evidence == null
		or evidence["gold_open"] != original.get("gold", 0)
		or evidence["powder_open"] != original.get("powder", 0)
	):
		return null
	for entry: Array in evidence["gold_rows"]:
		if entry[2] > 0 and entry[1] not in _local_only:
			return null
	return evidence


func _append(row: Array, active_after: int) -> bool:
	var cost := JSON.stringify(row).to_utf8_buffer().size() + 3
	if (
		_rows + 1 + active_after > MAX_ROWS
		or _bytes + cost + TERMINAL_BYTES * active_after > MAX_BYTES
	):
		return false
	if _rows % SEGMENT_ROWS == 0:
		_segments.append([])
	_segments[-1].append(row)
	_rows += 1
	_bytes += cost
	return true


func _fits_with_reservations(account: String, proposed: Dictionary, except_id: String = "") -> bool:
	if _active.is_empty():
		return true
	var total := proposed.duplicate()
	for id: String in _active:
		var pending: Dictionary = _active[id]
		if id == except_id:
			continue
		var accounts: Dictionary = pending["accounts"]
		var amounts: Dictionary = pending["amounts"]
		for resource: String in accounts:
			if (
				accounts[resource] == account
				and not Wire.credit(total, {resource: amounts[resource]}, 1)
			):
				return false
	return true


func _balance_copy(account: String) -> Dictionary:
	var amounts: Dictionary = _balances[account]
	return amounts.duplicate()


func _commit(changed: Dictionary) -> void:
	for account: String in changed:
		_balances[account] = changed[account]


## Explicit strategic base payment. No tactical receipt or transfer sink is
## fabricated. The coordinator replays the immutable base quote and location.
func spend_base(id: String, accounts: Dictionary, amounts: Dictionary) -> bool:
	return _apply(["b", id, accounts, amounts])


func base_spends() -> Dictionary:
	return _base_spent.duplicate(true)


func _base_spend(row: Array) -> bool:
	if (
		row.size() != 4
		or not Wire.id(row[1])
		or _base_spent.has(row[1])
		or not row[2] is Dictionary
		or not row[3] is Dictionary
	):
		return false
	var supplied: Dictionary = row[3]
	var amounts: Variant = Wire.amounts(supplied)
	var accounts: Variant = _base_backing(row[2] as Dictionary, supplied)
	if amounts == null or accounts == null or (amounts as Dictionary).is_empty():
		return false
	var changed: Variant = _funding_changes(accounts as Dictionary, amounts as Dictionary, -1)
	var normalized := ["b", row[1], accounts, amounts]
	if changed == null or not _append(normalized, active_count()):
		return false
	_commit(changed as Dictionary)
	_base_spent[row[1]] = {"accounts": accounts, "amounts": amounts}
	return true


func _base_backing(raw: Dictionary, supplied: Dictionary) -> Variant:
	if (
		raw.size() != supplied.size()
		or raw.size() > 2
		or not supplied.has("gold")
		or supplied.has("powder")
	):
		return null
	var accounts := {}
	for resource: Variant in supplied:
		if (
			not Wire.id(resource)
			or not Wire.id(raw.get(resource))
			or not _balances.has(raw[resource])
		):
			return null
		accounts[resource] = raw[resource]
	return accounts
