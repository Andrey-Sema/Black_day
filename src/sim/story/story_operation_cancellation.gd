class_name StoryOperationCancellation
extends RefCounted
## A pristine tactical launch was released. A separate signed type: no winner,
## outcome, casualties, or credit. The strategic coordinator may acknowledge it once.

const VERSION := 1
const DOMAIN := "black-day.story-operation-cancellation.v1:"

var run_id: String
var slot_id: String
var request: StoryOperationRequest
var proof: String
var origin_generation: String
var origin_fingerprint: String
var _signature: String


static func _issue(
	run: String,
	slot: String,
	expected: StoryOperationRequest,
	native_proof: String,
	origin: Dictionary = {}
) -> StoryOperationCancellation:
	var disposition := _create(run, slot, expected, native_proof, origin)
	if disposition != null:
		disposition._signature = Seal.signature_of(disposition._payload())
	return disposition


func matches(run: String, slot: String, expected: StoryOperationRequest) -> bool:
	return (
		run_id == run
		and slot_id == slot
		and request != null
		and request.same_as(expected)
		and Seal.verify(_payload(), _signature)
	)


func write() -> Dictionary:
	var row := _row()
	row["signature"] = _signature
	return row


static func read(raw: Variant) -> StoryOperationCancellation:
	if not raw is Dictionary:
		return null
	var row: Dictionary = raw
	if (
		row.size() != 10
		or SquadCommand.read_int(row.get("version")) != VERSION
		or row.get("disposition") != "cancelled"
		or SquadCommand.read_int(row.get("ticks")) != 0
		or not row.get("run") is String
		or not row.get("slot") is String
		or not row.get("proof") is String
		or not row.get("signature") is String
		or not StoryOperationResult.valid_origin(
			row.get("origin_generation"), row.get("origin_fingerprint")
		)
	):
		return null
	var disposition := _create(
		str(row["run"]),
		str(row["slot"]),
		StoryOperationRequest.read(row.get("request")),
		str(row["proof"]),
		{"generation": row["origin_generation"], "fingerprint": row["origin_fingerprint"]}
	)
	if disposition == null or not Seal.verify(disposition._payload(), row["signature"]):
		return null
	disposition._signature = row["signature"]
	return disposition


static func _create(
	run: String,
	slot: String,
	expected: StoryOperationRequest,
	native_proof: String,
	origin: Dictionary
) -> StoryOperationCancellation:
	if (
		not StoryCatalog.valid_id(run)
		or not StoryCatalog.valid_id(slot)
		or expected == null
		or not StoryOperationResult.valid_proof(native_proof)
		or not StoryOperationResult.valid_origin(
			origin.get("generation", ""), origin.get("fingerprint", "")
		)
	):
		return null
	var binding := StoryOperationRequest.read(expected.write())
	if binding == null:
		return null
	var disposition := StoryOperationCancellation.new()
	disposition.run_id = run
	disposition.slot_id = slot
	disposition.request = binding
	disposition.proof = native_proof
	disposition.origin_generation = origin.get("generation", "")
	disposition.origin_fingerprint = origin.get("fingerprint", "")
	return disposition


func _payload() -> String:
	return DOMAIN + JSON.stringify(_row())


func _row() -> Dictionary:
	return {
		"version": VERSION,
		"disposition": "cancelled",
		"run": run_id,
		"slot": slot_id,
		"request": request.write() if request != null else {},
		"ticks": 0,
		"proof": proof,
		"origin_generation": origin_generation,
		"origin_fingerprint": origin_fingerprint,
	}
