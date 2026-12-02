class_name SaveJournal
extends RefCounted
## Anti-rollback: the fingerprint (SHA-256) of the last version the game wrote of each save
## file, kept in a separate signed file (Seal). Copying a save aside and putting it back after
## a lost battle or a bad day brings back an older version: its fingerprint is not the last
## one, so the campaign loads unverified (still playable, no achievements, no records, and no
## "No second chances"). A save whose journal is missing or edited loads unverified too.
## The journal names the version being written before the save itself is replaced: a crash
## between the two writes leaves both versions acceptable, never an honest save refused.
## Not covered: restoring the whole user folder (journal included) at once. That needs a copy
## of the journal out of the player's reach (platform cloud, a server): docs/QUALITY.md.

const PATH: String = "user://save-journal.json"
const VERSION: int = 1
## Size cap: a fingerprint per save file, a few hundred bytes each.
const MAX_BYTES: int = 256 * 1024


## Writes [param text] to [param path] (atomically, CampaignFile.write_checkpoint) and records
## its fingerprint as the last version of that file.
static func write(path: String, text: String, journal: String = PATH) -> Error:
	var marks := _read(journal)
	var mark := text.sha256_text()
	var before: Variant = marks.get(path, {})
	var now := str((before as Dictionary).get("now", "")) if before is Dictionary else ""
	marks[path] = {"now": now, "next": mark}
	var error := _write(marks, journal)
	if error != OK:
		return error
	error = CampaignFile.write_checkpoint(text, path)
	marks[path] = {"now": mark if error == OK else now}
	var settled := _write(marks, journal)
	return error if error != OK else settled


## True when [param text], read from [param path], is the last version the game wrote there.
static func is_latest(path: String, text: String, journal: String = PATH) -> bool:
	var entry: Variant = _read(journal).get(path)
	if not entry is Dictionary:
		return false
	var mark := text.sha256_text()
	var known: Dictionary = entry
	return mark == str(known.get("now", "")) or mark == str(known.get("next", ""))


## Forgets [param path] (the save was deleted on purpose).
static func forget(path: String, journal: String = PATH) -> void:
	var marks := _read(journal)
	if marks.erase(path):
		_write(marks, journal)


## The fingerprints by file; empty when the journal is missing, too big, edited or unsigned.
static func _read(journal: String) -> Dictionary:
	var file := FileAccess.open(journal, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return {}
	var root: Variant = DataConvert.parse_json(file.get_as_text())
	if not root is Dictionary:
		return {}
	var data: Dictionary = root
	var marks: Variant = data.get("marks")
	if DataConvert.to_int(data.get("version")) != VERSION or not marks is Dictionary:
		return {}
	if not Seal.verify(JSON.stringify(marks), data.get("signature")):
		return {}
	return marks


static func _write(marks: Dictionary, journal: String) -> Error:
	# Sign what a reader will parse back: JSON.stringify sorts the keys of both.
	var canonical: Variant = JSON.parse_string(JSON.stringify(marks))
	var text := (
		JSON
		. stringify(
			{
				"version": VERSION,
				"marks": canonical,
				"signature": Seal.signature_of(JSON.stringify(canonical)),
			}
		)
	)
	return CampaignFile.write_checkpoint(text, journal)
