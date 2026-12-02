class_name CampaignFile
extends RefCounted
## App-side checkpoint storage. The completed day's previous checkpoint survives failed writes.
## Checkpoints go through the save journal (SaveJournal): one put back from a copy loads
## unverified.

const PATH: String = "user://siege-checkpoint.json"


static func save(state: CampaignState, path: String = PATH) -> Error:
	return SaveJournal.write(path, CampaignCodec.encode(state))


static func write_checkpoint(text: String, path: String) -> Error:
	var temporary := "%s.%d.tmp" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(text)
	file.flush()
	var error := file.get_error()
	file.close()
	var temporary_path := ProjectSettings.globalize_path(temporary)
	if error == OK:
		error = DirAccess.rename_absolute(temporary_path, ProjectSettings.globalize_path(path))
	if error != OK:
		DirAccess.remove_absolute(temporary_path)
	return error


static func load_checkpoint(db: GameDB, path: String = PATH) -> CampaignState:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 128 * 1024:
		return null
	var text := file.get_as_text()
	var state := CampaignCodec.decode(text, db)
	if state != null and not SaveJournal.is_latest(path, text):
		state.verified = false  # an older checkpoint put back, or one the game did not write
	return state
