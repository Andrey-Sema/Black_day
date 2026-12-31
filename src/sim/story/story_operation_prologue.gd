class_name StoryOperationPrologue
extends RefCounted
## The eight-day authored prologue operation uses CampaignFlow's actual mornings,
## peaceful days and native battle replay. Its final disposition is separate
## from an ordinary StoryProfile's completed campaign stage.

const META := &"strategic_prologue_receipt"
const VERSION := 1
const MISSION := StoryOperationEvacuated.MISSION
const Proof = preload("res://src/core/siege_proof.gd")


## The native owner's unchanged terminal receipt is the only route to an
## evacuation or secret ending. A fallback victory is not evidence.
static func capture(
	state: CampaignState,
	world: SimWorld,
	raw: Dictionary,
	kinds: Array[StringName],
	native_state: PackedInt64Array
) -> Dictionary:
	if state.story_id != MISSION or state.day != state.duration or raw.get("winner") != 0:
		return {}
	var report := raw.get("script") as PackedInt64Array
	if (
		report.size() != 10
		or report[5] != 1
		or report[8] <= 0
		or report[0] not in [ScriptedBattle.Outcome.AWAY, ScriptedBattle.Outcome.HELD]
		or native_state.size() < 5
		or native_state[1] != raw["generation"]
		or native_state[2] != raw["tick"]
		or native_state[4] != raw["winner"]
	):
		return {}
	native_state[1] = 1  # same canonical generation as BattleSave / SiegeProof.claim
	var proof := Proof._digest(native_state, true)
	var ending := "held" if report[0] == ScriptedBattle.Outcome.HELD else "evacuated"
	var row := {
		"version": VERSION, "ending": ending, "day": state.day, "ticks": raw["tick"], "proof": proof
	}
	if ending == "evacuated":
		var exported := StoryOperationEvacuated.capture(state, world, raw, kinds, proof)
		if exported == null:
			return {}
		row["evacuation"] = exported.write()
	return read(row, state.day)


static func read(raw: Variant, day: int) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var row: Dictionary = raw
	if (
		row.size() != 5 + int(row.has("evacuation"))
		or SquadCommand.read_int(row.get("version")) != VERSION
		or row.get("ending") not in ["held", "evacuated"]
		or SquadCommand.read_int(row.get("day")) != day
		or day < 1
		or SquadCommand.read_int(row.get("ticks")) < 1
		or not row.get("proof") is String
		or not str(row["proof"]).begins_with("defense-v")
		or not StoryOperationResult.valid_proof(str(row["proof"]))
		or (row["ending"] == "evacuated") != row.has("evacuation")
	):
		return {}
	if row.has("evacuation"):
		var escaped := StoryOperationEvacuated.read(row["evacuation"])
		if escaped == null or escaped.proof != row["proof"] or escaped.source_day != day:
			return {}
		if escaped.ticks != SquadCommand.read_int(row["ticks"]):
			return {}
	return row.duplicate(true)


## The signed profile binds the native export to the exact one-shot cargo debit.
static func matches_load(state: CampaignState, row: Dictionary) -> bool:
	if (
		state == null
		or state.evacuation_cargo.is_empty()
		or not StoryOperationCargo.valid_for(state)
	):
		return false
	if row.get("ending") == "held":
		return true
	var manifest := StoryOperationEvacuated.read(row.get("evacuation"))
	if manifest == null:
		return false
	for commodity: String in StoryOperationCargo.COMMODITIES:
		if (
			DataConvert.to_int(manifest.cargo[commodity]["load"])
			!= DataConvert.to_int(state.evacuation_cargo[commodity])
		):
			return false
	return true
