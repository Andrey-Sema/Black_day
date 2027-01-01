class_name StoryStrategicSnapshot
extends RefCounted
## One isolated strategic checkpoint, not another owner of a battle. An active pointer
## names an immutable separately signed generation. Reading it never deletes that generation.

var run_id: String
var slot_id: String
var story: StoryCampaignState
var turn: StrategicTurn
var receipt: StoryOperationResult
var cancellation: StoryOperationCancellation
var active_request: StoryOperationRequest
var active_generation: String
var active_digest: String
var active_tick: int
var active_proof: String
var active_origin_generation: String
var active_origin_fingerprint: String
var estate: StoryStrategicEstate
## Historical source receipt only; never a second spendable roster or treasury.
var evacuation: StoryOperationEvacuated
var pending_defeat: StoryOperationResult
var retreat_token: String = ""
var live_road: StrategicScout


static func capture(
	id: String,
	state: StoryCampaignState,
	cursor: StrategicTurn,
	slot: String,
	result: StoryOperationResult = null,
	binding: Dictionary = {},
	cancelled: StoryOperationCancellation = null
) -> StoryStrategicSnapshot:
	if (
		not StoryCatalog.valid_id(id)
		or not StoryCatalog.valid_id(slot)
		or state == null
		or cursor == null
		or cursor.road_map() == null
	):
		return null
	var saved := {}
	if not binding.is_empty():
		var request := _graph_request(cursor.pending_operation())
		if request == null or not _binding_shape(binding):
			return null
		saved = _active_row(request, binding)
	return read(
		cursor.road_map(),
		{
			"run_id": id,
			"slot_id": slot,
			"story": state.to_dict(),
			"turn": cursor.write(),
			"receipt": result.write() if result != null else {},
			"cancellation": cancelled.write() if cancelled != null else {},
			"active": saved,
		}
	)


func pending_request() -> StoryOperationRequest:
	return _graph_request(turn.pending_operation()) if turn != null else null


func last_request() -> StoryOperationRequest:
	return _graph_request(turn.last_operation()) if turn != null else null


func active_binding() -> Dictionary:
	if active_request == null:
		return {}
	return {
		"generation": active_generation,
		"fingerprint": active_digest,
		"tick": active_tick,
		"proof": active_proof,
		"origin_generation": active_origin_generation,
		"origin_fingerprint": active_origin_fingerprint,
	}


func evacuation_record() -> Dictionary:
	return evacuation.write() if evacuation != null else {}


func write() -> Dictionary:
	var raw := _wire()
	return raw if not raw.is_empty() and read(turn.road_map(), raw) != null else {}


## Clone through the same complete reader exactly once. Both this and write()
## build separate deep wire dictionaries; the caller never gets mutable aliases.
func validated_copy() -> StoryStrategicSnapshot:
	var raw := _wire()
	return read(turn.road_map(), raw) if not raw.is_empty() else null


## Build the detached typed wire dictionary. Both public consumers validate
## this raw representation before returning it or its reconstructed snapshot.
func _wire() -> Dictionary:
	if story == null or turn == null or turn.road_map() == null:
		return {}
	if (
		active_request == null
		and (
			not active_generation.is_empty()
			or not active_digest.is_empty()
			or active_tick != 0
			or not active_proof.is_empty()
			or not active_origin_generation.is_empty()
			or not active_origin_fingerprint.is_empty()
		)
	):
		return {}
	var active := _active_row(active_request, active_binding()) if active_request != null else {}
	var raw := {
		"run_id": run_id,
		"slot_id": slot_id,
		"story": story.to_dict(),
		"turn": turn.write(),
		"receipt": receipt.write() if receipt != null else {},
		"cancellation": cancellation.write() if cancellation != null else {},
		"active": active,
	}
	if estate != null:
		raw["estate"] = estate.write()
		raw["evacuation"] = evacuation_record()
		raw["pending_defeat"] = pending_defeat.write() if pending_defeat != null else {}
		raw["retreat_token"] = retreat_token
	elif evacuation != null or pending_defeat != null or not retreat_token.is_empty():
		return {}
	if live_road != null:
		if estate == null:
			return {}
		raw["live_road"] = live_road.write()
	return raw


static func read(map: StrategicRoadMap, raw: Variant) -> StoryStrategicSnapshot:
	if map == null or not raw is Dictionary:
		return null
	var data: Dictionary = raw
	if (
		data.size() != (11 if data.has("estate") else 7) + int(data.has("live_road"))
		or (data.has("estate") != data.has("evacuation"))
		or (data.has("evacuation") and not data["evacuation"] is Dictionary)
		or not data.get("run_id") is String
		or not data.get("slot_id") is String
		or not StoryCatalog.valid_id(str(data["run_id"]))
		or not StoryCatalog.valid_id(str(data["slot_id"]))
		or not data.get("receipt") is Dictionary
		or not data.get("cancellation") is Dictionary
		or not data.get("active") is Dictionary
	):
		return null
	var snapshot := StoryStrategicSnapshot.new()
	snapshot.run_id = str(data["run_id"])
	snapshot.slot_id = str(data["slot_id"])
	var story_raw: Variant = data.get("story")
	if not story_raw is Dictionary or (story_raw as Dictionary).size() != StoryCampaignState.FIELDS:
		return null
	snapshot.story = StoryCampaignState.read(story_raw)
	snapshot.turn = StrategicTurn.read(map, data.get("turn"))
	if snapshot.story == null or snapshot.turn == null:
		return null
	if (
		snapshot.story.latest_observation_day() > snapshot.turn.day()
		or snapshot.story.latest_memory_day() > snapshot.turn.day()
	):
		return null
	var completed: Dictionary = data["receipt"]
	var cancelled: Dictionary = data["cancellation"]
	var active: Dictionary = data["active"]
	if not snapshot._read_disposition(completed, cancelled) or not snapshot._read_active(active):
		return null
	if data.has("estate"):
		if not snapshot._read_defeat(data.get("pending_defeat"), data.get("retreat_token")):
			return null
		snapshot.estate = StoryStrategicEstate.read(map, data["estate"])
		if snapshot.estate == null or not snapshot.estate.valid_for(snapshot):
			return null
		var origin: Dictionary = data["evacuation"]
		if not origin.is_empty():
			snapshot.evacuation = StoryOperationEvacuated.read(origin)
			if snapshot.evacuation == null:
				return null
	if data.has("live_road"):
		snapshot.live_road = StrategicScout.read(snapshot.turn, data["live_road"])
		if snapshot.live_road == null:
			return null
	return snapshot if snapshot.road_valid() else null


func road_valid() -> bool:
	var configured := turn.encounter_rules()
	if live_road == null:
		return configured.is_empty()
	if estate == null:
		return false
	var rules := live_road.rules
	var foes: Dictionary = rules["pursuers"]
	var enemies := foes.keys()
	enemies.sort()
	var expected := {"army": rules["army"], "enemies": enemies}
	if rules.has("pursuit_delay_minutes"):
		expected["pursuit_delay_minutes"] = rules["pursuit_delay_minutes"]
	if configured != expected or not turn.road_map().has_node(str(rules["goal"])):
		return false
	var owner := estate.catalog.account_for(str(rules["actor"]))
	if owner.is_empty() or not estate.treasury.has_account(owner):
		return false
	for other: String in foes.values():
		var target := estate.catalog.account_for(other)
		if target.is_empty() or not estate.treasury.has_account(target):
			return false
	return true


func road_record() -> Dictionary:
	return live_road.write() if live_road != null else {}


func _read_disposition(result_row: Dictionary, cancelled_row: Dictionary) -> bool:
	var last := last_request()
	match turn.last_disposition():
		"":
			return (
				turn.last_operation().is_empty()
				and result_row.is_empty()
				and cancelled_row.is_empty()
			)
		"result":
			receipt = StoryOperationResult.read(result_row)
			return (
				last != null
				and cancelled_row.is_empty()
				and receipt != null
				and receipt.matches(run_id, slot_id, last)
			)
		"cancelled":
			cancellation = StoryOperationCancellation.read(cancelled_row)
			return (
				last != null
				and result_row.is_empty()
				and cancellation != null
				and cancellation.matches(run_id, slot_id, last)
			)
	return false


func _read_active(raw: Dictionary) -> bool:
	# Unreferenced candidate generations are not authority. A crash before pointer commit
	# preserves the previous prelaunch/suspended/result row; recovery may prune candidates.
	if raw.is_empty():
		return true
	var expected := pending_request()
	if expected == null or raw.size() != 7:
		return false
	var request := StoryOperationRequest.read(raw.get("request"))
	if request == null or not expected.same_as(request):
		return false
	var binding := raw.duplicate()
	binding.erase("request")
	if not _binding_shape(binding):
		return false
	var current := StoryOperationBattle.generation_binding(
		run_id, slot_id, expected, str(binding["generation"])
	)
	if not _binding_shape(current) or not _same_binding(binding, current):
		return false
	active_request = request
	active_generation = str(binding["generation"])
	active_digest = str(binding["fingerprint"])
	active_tick = SquadCommand.read_int(binding["tick"])
	active_proof = str(binding["proof"])
	active_origin_generation = str(binding["origin_generation"])
	active_origin_fingerprint = str(binding["origin_fingerprint"])
	return true


static func _graph_request(raw: Dictionary) -> StoryOperationRequest:
	if raw.is_empty():
		return null
	var encoded := raw.duplicate()
	encoded["version"] = StoryOperationRequest.VERSION
	return StoryOperationRequest.read(encoded)


static func _binding_shape(binding: Dictionary) -> bool:
	return (
		binding.size() == 6
		and binding.get("generation") is String
		and binding.get("fingerprint") is String
		and binding.get("proof") is String
		and binding.get("origin_generation") is String
		and binding.get("origin_fingerprint") is String
		and SquadCommand.read_int(binding.get("tick")) >= 0
	)


static func _same_binding(left: Dictionary, right: Dictionary) -> bool:
	return (
		str(left["generation"]) == str(right["generation"])
		and str(left["fingerprint"]) == str(right["fingerprint"])
		and str(left["proof"]) == str(right["proof"])
		and str(left["origin_generation"]) == str(right["origin_generation"])
		and str(left["origin_fingerprint"]) == str(right["origin_fingerprint"])
		and SquadCommand.read_int(left["tick"]) == SquadCommand.read_int(right["tick"])
	)


static func _active_row(request: StoryOperationRequest, binding: Dictionary) -> Dictionary:
	var row := binding.duplicate()
	row["request"] = request.write()
	return row


func _read_defeat(raw: Variant, retreat: Variant) -> bool:
	if not raw is Dictionary or not retreat is String:
		return false
	retreat_token = str(retreat)
	if not retreat_token.is_empty():
		if (
			receipt == null
			or StoryOperationRetreat.quote(receipt).is_empty()
			or StoryOperationRetreat.token(receipt) != retreat_token
		):
			return false
	var body: Dictionary = raw
	if body.is_empty():
		return true
	pending_defeat = StoryOperationResult.read(body)
	return (
		pending_defeat != null
		and active_request != null
		and pending_defeat.matches(run_id, slot_id, active_request)
		and pending_defeat.origin_generation == active_generation
		and pending_defeat.origin_fingerprint == active_digest
		and pending_defeat.ticks >= active_tick
		and not StoryOperationRetreat.quote(pending_defeat).is_empty()
		and StoryOperationCheckpoint.terminal_continues(
			run_id, slot_id, active_request, active_binding(), pending_defeat
		)
	)
