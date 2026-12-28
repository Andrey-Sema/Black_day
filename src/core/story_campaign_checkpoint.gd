class_name StoryCampaignCheckpoint
extends RefCounted
## Isolated strategic prototype slots, not legacy StoryFlow profiles or battle saves.
## Only the narrative state is stored until the world and operation contracts are agreed.

const DIRECTORY: String = "user://story-campaign"
const VERSION: int = 1
## Includes all four maximally populated narrative fields without sharing the legacy cap.
const MAX_BYTES: int = 1024 * 1024


static func slot_path(profile_id: String, slot_id: String) -> String:
	if not StoryCatalog.valid_id(profile_id) or not StoryCatalog.valid_id(slot_id):
		return ""
	return DIRECTORY.path_join(profile_id).path_join(slot_id + ".json")


static func save_slot(profile_id: String, slot_id: String, state: StoryCampaignState) -> Error:
	var path := slot_path(profile_id, slot_id)
	if path.is_empty() or state == null:
		return ERR_INVALID_PARAMETER
	var text := encode(profile_id, slot_id, state)
	if text.is_empty():
		return ERR_INVALID_DATA
	var error := DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(path.get_base_dir())
	)
	if error != OK:
		return error
	return CampaignFile.write_checkpoint(text, path)


static func load_slot(profile_id: String, slot_id: String) -> StoryCampaignState:
	var path := slot_path(profile_id, slot_id)
	if path.is_empty():
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	return decode(file.get_as_text(), profile_id, slot_id)


static func encode(profile_id: String, slot_id: String, state: StoryCampaignState) -> String:
	if slot_path(profile_id, slot_id).is_empty() or state == null:
		return ""
	var payload := {
		"version": VERSION,
		"profile": profile_id,
		"slot": slot_id,
		"state": state.to_dict(),
	}
	# Sign the canonical representation read back by JSON (including real numbers).
	var canonical: Variant = DataConvert.parse_json(JSON.stringify(payload))
	var text := JSON.stringify(
		{"payload": canonical, "signature": Seal.signature_of(JSON.stringify(canonical))}
	)
	return text if text.to_utf8_buffer().size() <= MAX_BYTES else ""


static func decode(text: String, profile_id: String, slot_id: String) -> StoryCampaignState:
	if slot_path(profile_id, slot_id).is_empty() or text.to_utf8_buffer().size() > MAX_BYTES:
		return null
	var raw: Variant = DataConvert.parse_json(text)
	if not raw is Dictionary:
		return null
	var root: Dictionary = raw
	if root.size() != 2 or not root.get("payload") is Dictionary:
		return null
	var payload: Dictionary = root["payload"]
	if not _matches(payload, profile_id, slot_id):
		return null
	if not Seal.verify(JSON.stringify(payload), root.get("signature")):
		return null
	return StoryCampaignState.read(payload.get("state"))


static func _matches(payload: Dictionary, profile_id: String, slot_id: String) -> bool:
	if (
		payload.size() != 4
		or not payload.get("profile") is String
		or not payload.get("slot") is String
		or not payload.get("state") is Dictionary
	):
		return false
	var version: Variant = payload.get("version")
	if not (version is int or version is float):
		return false
	return (
		version == VERSION
		and str(payload["profile"]) == profile_id
		and str(payload["slot"]) == slot_id
	)
