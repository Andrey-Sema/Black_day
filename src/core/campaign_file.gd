class_name CampaignFile
extends RefCounted
## App-side checkpoint storage. The completed day's previous checkpoint survives failed writes.

const PATH: String = "user://siege-checkpoint.json"


static func save(state: CampaignState, path: String = PATH) -> Error:
	return write_checkpoint(CampaignCodec.encode(state), path)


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
	return CampaignCodec.decode(file.get_as_text(), db)
