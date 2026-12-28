class_name StoryOperationEvidence
extends RefCounted
## Read-only observations from the validated native receipt and the settled local
## campaign ledger. This is not a balance, a strategic roster, or an order to transfer either.

const COUNTS: Array[String] = [
	"entered",
	"alive",
	"escaped",
	"lost",
	"powder_before",
	"powder_left",
	"powder_used",
	"gold_before",
	"gold_after",
	"gold_credits",
	"gold_spent",
]
const SQUAD_ROW := 5  # NativeSiegeSession::receipt: team, slots, routed, escaped, awareness
const TROOP_ROW := 4  # squad, definition, HP surviving the operation, max HP

var entered: int
var alive: int
var escaped: int
var lost: int
var powder_before: int
var powder_left: int
var powder_used: int
var warehouse_lost: bool
var gold_before: int
var gold_after: int
var gold_credits: int
var gold_spent: int


## The transaction has already checked every receipt row against the reconstructed army
## and the owner. The arena includes fatal slots and anyone who joined during the battle.
static func from_receipt(
	row: Dictionary, db: GameDB, kinds: Array[StringName], powder: int, gold: int
) -> StoryOperationEvidence:
	var evidence := StoryOperationEvidence.new()
	evidence._troops(row, db, kinds)
	evidence.powder_before = powder
	evidence.powder_left = row["powder"]
	evidence.powder_used = row["powder_spent"]
	evidence.warehouse_lost = row["warehouse_lost"]
	evidence.gold_before = gold
	evidence.gold_after = gold
	return read(evidence.write())


func _troops(row: Dictionary, db: GameDB, kinds: Array[StringName]) -> void:
	var squads: PackedInt64Array = row["squads"]
	var troops: PackedInt64Array = row["troops"]
	var cursor := 0
	for i in range(0, squads.size(), SQUAD_ROW):
		var count := squads[i + 1]
		var kind := kinds[troops[cursor + 1]]
		if squads[i] == 0 and not db.get_unit(kind).civilian:
			entered += count
			escaped += squads[i + 3]
			for slot in count:
				alive += int(troops[cursor + slot * TROOP_ROW + 2] > 0)
		cursor += count * TROOP_ROW
	lost = entered - alive - escaped


## Appended entries only, including the normal end-of-day settlement. Don't call a
## difference in two balances "spending": credits and debits must independently sum.
func with_wallet(before: Array, state: CampaignState) -> StoryOperationEvidence:
	var after := state.ledger.to_array()
	if not state.audit().is_empty() or before != after.slice(0, before.size()):
		return null
	var evidence := read(write())
	if evidence == null:
		return null
	for i in range(before.size(), after.size()):
		var row: Array = after[i]
		var amount := DataConvert.to_int(row[2])
		evidence.gold_credits += maxi(amount, 0)
		evidence.gold_spent += maxi(-amount, 0)
	evidence.gold_after = state.gold
	return read(evidence.write())


func write() -> Dictionary:
	var row := {"warehouse_lost": warehouse_lost}
	for key: String in COUNTS:
		row[key] = get(key)
	return row


static func read(raw: Variant) -> StoryOperationEvidence:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if row.size() != COUNTS.size() + 1 or not row.get("warehouse_lost") is bool:
		return null
	var evidence := StoryOperationEvidence.new()
	evidence.warehouse_lost = DataConvert.to_bool(row["warehouse_lost"])
	for key: String in COUNTS:
		var raw_count: Variant = row.get(key)
		if not (raw_count is int or raw_count is float):
			return null
		var count := SquadCommand.read_int(raw_count)
		if count < 0:
			return null
		evidence.set(key, count)
	var alive_count := evidence.alive + evidence.escaped + evidence.lost
	var balance := evidence.gold_before + evidence.gold_credits - evidence.gold_spent
	return evidence if alive_count == evidence.entered and balance == evidence.gold_after else null
