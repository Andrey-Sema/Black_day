class_name RecordBook
extends RefCounted
## Personal records. Each record keeps the replay of the run that set it, so it can be proven
## by re-simulation (RecordAudit; tools/verify_record.gd), and the file is signed (Seal) so an
## edited number is dropped on load instead of shown.

const PATH: String = "user://records.json"
const VERSION: int = 1

var endless_waves: int = 0
var endless_replay: Dictionary = {}
var _path: String = PATH


static func load_local(path: String = PATH) -> RecordBook:
	var book := RecordBook.new()
	book._path = path
	if not FileAccess.file_exists(path):
		return book
	var raw: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not raw is Dictionary:
		return book
	var root: Dictionary = raw
	var data: Variant = root.get("records")
	if DataConvert.to_int(root.get("version")) != VERSION or not data is Dictionary:
		return book
	if not Seal.verify(JSON.stringify(data), root.get("signature")):
		return book
	var records: Dictionary = data
	var replay: Variant = records.get("endless_replay")
	if replay is Dictionary:
		book.endless_waves = maxi(0, DataConvert.to_int(records.get("endless_waves")))
		book.endless_replay = replay
	return book


## Keeps [param waves] with its replay when it beats the current endless record.
func submit_endless(waves: int, replay: Replay) -> bool:
	if waves <= endless_waves:
		return false
	endless_waves = waves
	endless_replay = replay.to_dict()
	return save_local() == OK


func save_local() -> Error:
	var records := {"endless_waves": endless_waves, "endless_replay": endless_replay}
	var canonical: Dictionary = JSON.parse_string(JSON.stringify(records))
	var root := {
		"version": VERSION,
		"records": canonical,
		"signature": Seal.signature_of(JSON.stringify(canonical)),
	}
	return CampaignFile.write_checkpoint(JSON.stringify(root), _path)


## Re-simulates the stored endless run; true when it reaches the recorded waves.
func verify_endless(db: GameDB, max_ticks: int) -> bool:
	var replay := Replay.from_dict(endless_replay) if not endless_replay.is_empty() else null
	return replay != null and RecordAudit.verify_endless(db, replay, endless_waves, max_ticks)
