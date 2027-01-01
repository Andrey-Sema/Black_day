class_name StoryCampaignCheckpoint
extends RefCounted
## Isolated strategic prototype slots, not legacy StoryFlow profiles or battle saves.
## Version 3 narrative unchanged. Strategic persistence requires a funded estate.
## Version 6: estate with immutable evacuation origin and durable defeat decision.
## The retired bare strategic V2 envelope does not open or get overwritten.
## Neither narrative nor strategic mode silently overwrites the other.

const DIRECTORY: String = "user://story-campaign"
const VERSION: int = 3
const ESTATE_VERSION: int = 6
const RETINUE_VERSION: int = 7
const LIVE_ROAD_VERSION: int = 8
## Bounded actor memories plus the four original narrative fields.
const MAX_BYTES: int = 2 * 1024 * 1024
## The 3 MiB base envelope plus <=384 KiB treasury, <=256 KiB rosters,
## <=128 KiB holdings and <=96 KiB permits, with room for canonical headers.
const ESTATE_MAX_BYTES: int = 4 * 1024 * 1024


static func slot_path(profile_id: String, slot_id: String) -> String:
	if not StoryCatalog.valid_id(profile_id) or not StoryCatalog.valid_id(slot_id):
		return ""
	return DIRECTORY.path_join(profile_id).path_join(slot_id + ".json")


static func save_slot(profile_id: String, slot_id: String, state: StoryCampaignState) -> Error:
	var path := slot_path(profile_id, slot_id)
	if path.is_empty() or state == null:
		return ERR_INVALID_PARAMETER
	return _write_slot(path, encode(profile_id, slot_id, state), profile_id, slot_id, VERSION)


static func load_slot(profile_id: String, slot_id: String) -> StoryCampaignState:
	var text := _read_slot(profile_id, slot_id, MAX_BYTES)
	return decode(text, profile_id, slot_id) if not text.is_empty() else null


static func save_strategic_slot(
	profile_id: String, slot_id: String, snapshot: StoryStrategicSnapshot
) -> Error:
	var path := slot_path(profile_id, slot_id)
	if (
		path.is_empty()
		or snapshot == null
		or snapshot.run_id != profile_id
		or snapshot.slot_id != slot_id
	):
		return ERR_INVALID_PARAMETER
	if snapshot.turn == null:
		return ERR_INVALID_DATA
	var map := snapshot.turn.road_map()
	# Both checks are intentional: a mutable Variant can have an invalid raw
	# type (e.g. StringName), which JSON canonicalization would normalize.
	var text := encode_strategic(profile_id, slot_id, snapshot)
	var candidate := decode_strategic(text, profile_id, slot_id, map)
	if candidate == null:
		return ERR_INVALID_DATA
	var existed := FileAccess.file_exists(path)
	var previous := _read_slot(profile_id, slot_id, ESTATE_MAX_BYTES) if existed else ""
	if not _allowed_transition_text(existed, previous, profile_id, slot_id, candidate):
		return ERR_INVALID_DATA
	var error := _write_strategic_checked(path, text, profile_id, slot_id, existed, previous)
	# The map rename is the sole commit point. Cleanup never revises the result.
	# An ordinary map save has no prior/current tactical generation to prune.
	# For every operation-bearing snapshot keep the existing cold recovery path.
	if error == OK and (candidate.last_request() != null or candidate.pending_request() != null):
		recover_strategic_slot(profile_id, slot_id, map)
	return error


## Use on recovery (before opening a tactical owner) or after atomic map commit. Loading by
## itself is read-only; uncommitted generations must not become implicit resume candidates.
static func recover_strategic_slot(
	profile_id: String, slot_id: String, map: StrategicRoadMap
) -> Error:
	var committed := load_strategic_slot(profile_id, slot_id, map)
	return ERR_INVALID_DATA if committed == null else _prune_committed(committed)


static func load_strategic_slot(
	profile_id: String, slot_id: String, map: StrategicRoadMap
) -> StoryStrategicSnapshot:
	var text := _read_slot(profile_id, slot_id, ESTATE_MAX_BYTES)
	return decode_strategic(text, profile_id, slot_id, map) if not text.is_empty() else null


static func encode(profile_id: String, slot_id: String, state: StoryCampaignState) -> String:
	if slot_path(profile_id, slot_id).is_empty() or state == null:
		return ""
	return _sign(
		{
			"version": VERSION,
			"profile": profile_id,
			"slot": slot_id,
			"state": state.to_dict(),
		},
		MAX_BYTES
	)


static func encode_strategic(
	profile_id: String, slot_id: String, snapshot: StoryStrategicSnapshot
) -> String:
	if (
		slot_path(profile_id, slot_id).is_empty()
		or snapshot == null
		or snapshot.run_id != profile_id
		or snapshot.slot_id != slot_id
		or snapshot.estate == null
	):
		return ""
	var data := snapshot.write()
	if data.is_empty():
		return ""
	var version := _strategic_version(snapshot)
	return _sign(
		{
			"version": version,
			"profile": profile_id,
			"slot": slot_id,
			"strategic": data,
		},
		ESTATE_MAX_BYTES
	)


static func decode(text: String, profile_id: String, slot_id: String) -> StoryCampaignState:
	var payload := _signed_payload(text, MAX_BYTES)
	if not _matches(payload, profile_id, slot_id, VERSION):
		return null
	return StoryCampaignState.read(payload.get("state"))


static func decode_strategic(
	text: String, profile_id: String, slot_id: String, map: StrategicRoadMap
) -> StoryStrategicSnapshot:
	var payload := _signed_payload(text, ESTATE_MAX_BYTES)
	var version := SquadCommand.read_int(payload.get("version"))
	if (
		version not in [ESTATE_VERSION, RETINUE_VERSION, LIVE_ROAD_VERSION]
		or not _matches(payload, profile_id, slot_id, version)
	):
		return null
	var restored := StoryStrategicSnapshot.read(map, payload.get("strategic"))
	return (
		restored
		if (
			restored != null
			and restored.estate != null
			and _strategic_version(restored) == version
			and restored.run_id == profile_id
			and restored.slot_id == slot_id
		)
		else null
	)


static func _strategic_version(snapshot: StoryStrategicSnapshot) -> int:
	if snapshot.live_road != null:
		return LIVE_ROAD_VERSION
	return RETINUE_VERSION if snapshot.estate.retinue_enabled() else ESTATE_VERSION


static func _allowed_transition(
	path: String, profile_id: String, slot_id: String, candidate: StoryStrategicSnapshot
) -> bool:
	var existed := FileAccess.file_exists(path)
	var previous := _read_slot(profile_id, slot_id, ESTATE_MAX_BYTES) if existed else ""
	return _allowed_transition_text(existed, previous, profile_id, slot_id, candidate)


static func _allowed_transition_text(
	existed: bool,
	previous: String,
	profile_id: String,
	slot_id: String,
	candidate: StoryStrategicSnapshot
) -> bool:
	if candidate.estate == null:
		return false
	if not existed:
		# The map and pending token must be durable before any new tactical artifact/result.
		return (
			candidate.last_request() == null
			and candidate.active_request == null
			and candidate.pending_request() == null
			and candidate.estate.treasury.active_count() == 0
		)
	var before := decode_strategic(previous, profile_id, slot_id, candidate.turn.road_map())
	return (
		before != null
		and _strategic_version(before) == _strategic_version(candidate)
		and _continues(before, candidate)
		and StoryStrategicTransactions.continues(before, candidate)
	)


static func _continues(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	if (
		after.turn.minute() < before.turn.minute()
		or not after.story.preserves_history_of(before.story)
		or before.evacuation_record() != after.evacuation_record()
	):
		return false
	var old_completed := _completed_count(before)
	var new_completed := _completed_count(after)
	if new_completed < old_completed or new_completed > old_completed + 1:
		return false
	if (
		new_completed == old_completed
		and (
			_disposition(before) != _disposition(after)
			or before.retreat_token != after.retreat_token
		)
	):
		return false
	var pending := before.pending_request()
	if pending == null:
		# Commit the next prelaunch token before accepting its candidate or disposition.
		return new_completed == old_completed and after.active_request == null
	if pending.same_as(after.pending_request()):
		return new_completed == old_completed and _next_generation(before, after)
	# A terminal commit must settle the exact previously durable request and source
	# generation. One may continue travelling afterwards, but not skip a disposition.
	return (
		new_completed == old_completed + 1
		and pending.same_as(after.last_request())
		and after.active_request == null
		and _terminal_origin(before, after)
	)


static func _completed_count(snapshot: StoryStrategicSnapshot) -> int:
	var sequence := SquadCommand.read_int(snapshot.turn.write().get("operation_seq"))
	return sequence - int(snapshot.pending_request() != null)


static func _disposition(snapshot: StoryStrategicSnapshot) -> String:
	if snapshot.receipt != null:
		return JSON.stringify(snapshot.receipt.write())
	return JSON.stringify(snapshot.cancellation.write()) if snapshot.cancellation != null else ""


static func _next_generation(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	if after.active_request == null:
		return before.active_request == null
	if before.active_request != null and before.active_generation == after.active_generation:
		return before.active_binding() == after.active_binding()
	if before.pending_defeat != null:
		return (
			after.pending_defeat == null
			and StoryOperationCheckpoint.retry_continues(
				before.run_id,
				before.slot_id,
				before.active_request,
				before.active_binding(),
				after.active_binding()
			)
		)
	return (
		after.active_tick >= before.active_tick
		and after.active_origin_generation == before.active_generation
		and after.active_origin_fingerprint == before.active_digest
		and (
			before.active_request == null
			or StoryOperationCheckpoint.continues(
				before.run_id,
				before.slot_id,
				before.active_request,
				before.active_binding(),
				after.active_binding()
			)
		)
	)


static func _terminal_origin(before: StoryStrategicSnapshot, after: StoryStrategicSnapshot) -> bool:
	if after.receipt != null:
		if not after.retreat_token.is_empty():
			if (
				before.pending_defeat == null
				or before.pending_defeat.write() != after.receipt.write()
			):
				return false
		return (
			after.receipt.origin_generation == before.active_generation
			and after.receipt.origin_fingerprint == before.active_digest
			and after.receipt.ticks >= before.active_tick
			and (
				(
					before.active_request == null
					and (after.receipt.strategic == null or not after.receipt.strategic.multiday())
				)
				or StoryOperationCheckpoint.terminal_continues(
					before.run_id,
					before.slot_id,
					before.active_request,
					before.active_binding(),
					after.receipt
				)
			)
		)
	return (
		after.cancellation != null
		and before.active_tick == 0
		and after.cancellation.origin_generation == before.active_generation
		and after.cancellation.origin_fingerprint == before.active_digest
	)


static func _prune_committed(snapshot: StoryStrategicSnapshot) -> Error:
	var last := snapshot.last_request()
	var pending := snapshot.pending_request()
	var error := OK
	if last != null:
		error = StoryOperationBattle.prune_generations(snapshot.run_id, snapshot.slot_id, last, "")
	if pending != null:
		var next := StoryOperationBattle.prune_generations(
			snapshot.run_id, snapshot.slot_id, pending, snapshot.active_generation
		)
		if error == OK:
			error = next
	return error


## The previous bytes already passed the signed strategic decoder and version
## check. Refuse a changed or newly created slot instead of parsing that same
## signature/header again. This is not a lock across independent writers.
static func _write_strategic_checked(
	path: String, text: String, profile_id: String, slot_id: String, existed: bool, previous: String
) -> Error:
	if (
		path.is_empty()
		or text.is_empty()
		or path != slot_path(profile_id, slot_id)
		or FileAccess.file_exists(path) != existed
		or (existed and _read_slot(profile_id, slot_id, ESTATE_MAX_BYTES) != previous)
	):
		return ERR_INVALID_DATA
	var error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(path.get_base_dir())
	)
	return CampaignFile.write_checkpoint(text, path) if error == OK else error


static func _write_slot(
	path: String, text: String, profile_id: String, slot_id: String, expected: int
) -> Error:
	if text.is_empty():
		return ERR_INVALID_DATA
	if FileAccess.file_exists(path):
		var old := _read_slot(profile_id, slot_id, ESTATE_MAX_BYTES)
		var existing := _signed_payload(old, ESTATE_MAX_BYTES)
		# Header only: an old active battle reference can legitimately have been consumed
		# already and must still be replaceable atomically by a new map checkpoint.
		if not _matches(existing, profile_id, slot_id, expected):
			return ERR_INVALID_DATA
	var error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(path.get_base_dir())
	)
	return CampaignFile.write_checkpoint(text, path) if error == OK else error


static func _read_slot(profile_id: String, slot_id: String, limit: int) -> String:
	var path := slot_path(profile_id, slot_id)
	if path.is_empty():
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	return file.get_as_text() if file != null and file.get_length() <= limit else ""


static func _sign(payload: Dictionary, limit: int) -> String:
	# Sign what the reader will parse back, including real numbers.
	var canonical: Variant = DataConvert.parse_json(JSON.stringify(payload))
	var text := JSON.stringify(
		{"payload": canonical, "signature": Seal.signature_of(JSON.stringify(canonical))}
	)
	return text if text.to_utf8_buffer().size() <= limit else ""


static func _signed_payload(text: String, limit: int) -> Dictionary:
	if text.is_empty() or text.to_utf8_buffer().size() > limit:
		return {}
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		return {}
	var root: Dictionary = raw
	if root.size() != 2 or not root.get("payload") is Dictionary:
		return {}
	var payload: Dictionary = root["payload"]
	return payload if Seal.verify(JSON.stringify(payload), root.get("signature")) else {}


static func _matches(
	payload: Dictionary, profile_id: String, slot_id: String, version: int
) -> bool:
	if (
		slot_path(profile_id, slot_id).is_empty()
		or payload.size() != 4
		or not payload.get("profile") is String
		or not payload.get("slot") is String
	):
		return false
	if version == VERSION and not payload.get("state") is Dictionary:
		return false
	if (
		version in [ESTATE_VERSION, RETINUE_VERSION, LIVE_ROAD_VERSION]
		and not payload.get("strategic") is Dictionary
	):
		return false
	return (
		SquadCommand.read_int(payload.get("version")) == version
		and str(payload["profile"]) == profile_id
		and str(payload["slot"]) == slot_id
	)
