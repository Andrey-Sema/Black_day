class_name StoryOperationResult
extends RefCounted
## A terminal native receipt bound to one strategic slot. It is not a financial transfer.
## The local Seal authenticates the adapter's recorded disposition, not hostile code with
## access to the game signer. Only the live battle adapter issues the disposition.

const VERSION := 2
const DOMAIN := "black-day.story-operation-result.v2:"
const NativeProof = preload("res://src/core/siege_proof.gd")
const ENDINGS: Array[String] = ["held", "evacuated", "won", "lost"]

var run_id: String
var slot_id: String
var request: StoryOperationRequest
var winner: int
var ending: String
var ticks: int
var proof: String
var origin_generation: String
var origin_fingerprint: String
var evidence: StoryOperationEvidence
var strategic: StoryOperationReturn
var _signature: String


static func _issue(
	run: String,
	slot: String,
	p_request: StoryOperationRequest,
	p_winner: int,
	p_ending: String,
	p_ticks: int,
	p_proof: String,
	p_evidence: StoryOperationEvidence = null,
	origin: Dictionary = {}
) -> StoryOperationResult:
	var result := _create(
		run, slot, p_request, p_winner, p_ending, p_ticks, p_proof, p_evidence, origin
	)
	if result != null:
		result._signature = Seal.signature_of(result._payload())
	return result


func matches(run: String, slot: String, expected: StoryOperationRequest) -> bool:
	return (
		run_id == run
		and slot_id == slot
		and request != null
		and request.same_as(expected)
		and Seal.verify(_payload(), _signature)
	)


func funding_evidence() -> Dictionary:
	return strategic.funding_evidence() if strategic != null else {}


func player_team() -> int:
	return _player_team(proof)


func succeeded() -> bool:
	return player_team() >= 0 and winner == player_team()


static func _player_team(text: String) -> int:
	if text.begins_with(NativeProof.DOMAIN):
		return 1
	return 0 if text.begins_with("defense-v") else -1


static func _ending_valid(side: int, outcome: String, native_proof: String) -> bool:
	var team := _player_team(native_proof)
	if team < 0 or (side != team) != (outcome == "lost"):
		return false
	return team == 0 or outcome in ["won", "lost"]


func write() -> Dictionary:
	var row := _row()
	row["signature"] = _signature
	return row


static func read(raw: Variant) -> StoryOperationResult:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if not _valid_row(row):
		return null
	var stock: StoryOperationEvidence
	if row.has("evidence"):
		stock = StoryOperationEvidence.read(row["evidence"])
		if stock == null:
			return null
	var origin := {"generation": row["origin_generation"], "fingerprint": row["origin_fingerprint"]}
	if row.has("strategic"):
		origin["strategic"] = StoryOperationReturn.read(row["strategic"])
		if origin["strategic"] == null:
			return null
	var result := _create(
		str(row["run"]),
		str(row["slot"]),
		StoryOperationRequest.read(row["request"]),
		_integer(row["winner"]),
		str(row["ending"]),
		_integer(row["ticks"]),
		str(row["proof"]),
		stock,
		origin
	)
	if result == null or not Seal.verify(result._payload(), row["signature"]):
		return null
	result._signature = row["signature"]
	return result


static func _valid_row(row: Dictionary) -> bool:
	return (
		row.size() == 11 + int(row.has("evidence")) + int(row.has("strategic"))
		and _integer(row.get("version")) == VERSION
		and row.get("run") is String
		and row.get("slot") is String
		and row.get("ending") is String
		and row.get("proof") is String
		and row.get("signature") is String
		and valid_origin(row.get("origin_generation"), row.get("origin_fingerprint"))
		and row.has("winner")
		and row.has("ticks")
		and row.has("request")
	)


static func _create(
	run: String,
	slot: String,
	p_request: StoryOperationRequest,
	p_winner: int,
	p_ending: String,
	p_ticks: int,
	p_proof: String,
	p_evidence: StoryOperationEvidence,
	origin: Dictionary
) -> StoryOperationResult:
	if (
		not StoryCatalog.valid_id(run)
		or not StoryCatalog.valid_id(slot)
		or p_request == null
		or p_winner not in [0, 1]
		or p_ending not in ENDINGS
		or not _ending_valid(p_winner, p_ending, p_proof)
		or (_player_team(p_proof) == 1 and p_evidence != null)
		or p_ticks < 1
		or p_ticks > 2147483647
		or not valid_proof(p_proof)
		or not valid_origin(origin.get("generation", ""), origin.get("fingerprint", ""))
	):
		return null
	var binding := StoryOperationRequest.read(p_request.write())
	if binding == null:
		return null
	var result := StoryOperationResult.new()
	result.run_id = run
	result.slot_id = slot
	result.request = binding
	result.winner = p_winner
	result.ending = p_ending
	result.ticks = p_ticks
	result.proof = p_proof
	result.origin_generation = origin.get("generation", "")
	result.origin_fingerprint = origin.get("fingerprint", "")
	if p_evidence != null:
		result.evidence = StoryOperationEvidence.read(p_evidence.write())
		if result.evidence == null:
			return null
	if origin.has("strategic"):
		if not origin["strategic"] is StoryOperationReturn:
			return null
		var facts: StoryOperationReturn = origin["strategic"]
		result.strategic = StoryOperationReturn.read(facts.write())
		if result.strategic == null:
			return null
		if (
			result.strategic.multiday()
			and (
				result.strategic.elapsed_ticks() != p_ticks
				or result.strategic.final_proof() != p_proof
				or _player_team(p_proof) != 0
				or (
					p_ending != "lost"
					and result.strategic.completed_days() != result.strategic.authored_days()
				)
			)
		):
			return null
	return result


func _payload() -> String:
	return DOMAIN + JSON.stringify(_row())


func _row() -> Dictionary:
	var row := {
		"version": VERSION,
		"run": run_id,
		"slot": slot_id,
		"request": request.write() if request != null else {},
		"winner": winner,
		"ending": ending,
		"ticks": ticks,
		"proof": proof,
		"origin_generation": origin_generation,
		"origin_fingerprint": origin_fingerprint,
	}
	if evidence != null:
		row["evidence"] = evidence.write()
	if strategic != null:
		row["strategic"] = strategic.write()
	return row


## Syntax only. A live native proof or exact replay is verified by the adapter,
## and neither a syntactically valid digest nor an unsigned result is a receipt.
static func valid_proof(text: String) -> bool:
	var at := text.find(":")
	if text.begins_with(NativeProof.DOMAIN):
		return _lower_hex(text.substr(NativeProof.DOMAIN.length()), 64)
	if not text.begins_with("defense-v") or at < 9 or at > 14 or text.length() != at + 65:
		return false
	var label := text.substr(9, at - 9)
	if not label.is_valid_int() or label.to_int() < 1 or label != str(label.to_int()):
		return false
	var alphabet := "0123456789abcdef"
	for i in range(at + 1, text.length()):
		if text[i] not in alphabet:
			return false
	return true


static func valid_origin(generation: Variant, fingerprint: Variant) -> bool:
	if not generation is String or not fingerprint is String:
		return false
	if generation == "" and fingerprint == "":
		return true
	return _lower_hex(str(generation), 32) and _lower_hex(str(fingerprint), 64)


static func _lower_hex(text: String, size: int) -> bool:
	if text.length() != size:
		return false
	for character: String in text:
		if not character in "0123456789abcdef":
			return false
	return true


static func _integer(value: Variant) -> int:
	return SquadCommand.read_int(value) if value is int or value is float else -1
