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


## A historical fingerprint can outlive a file. Reserve the ID even when
## the physical file is absent; an existing unreadable journal is not proof
## that the ID is free. A successfully verified empty journal is distinct.
static func has_record(path: String, journal: String = PATH) -> bool:
	if not FileAccess.file_exists(journal):
		return DirAccess.dir_exists_absolute(journal)
	var checked: Variant = _read_checked(journal)
	return not checked is Dictionary or (checked as Dictionary).has(path)


## New owners may need more than one marked file. Bound the peak two-phase
## record (now and next both full SHA-256 hex digests), using the real canonical
## signed encoder, before committing any new identity.
static func new_mark_capacity(paths: PackedStringArray, journal: String = PATH) -> bool:
	var marks: Dictionary = {}
	if FileAccess.file_exists(journal):
		var checked: Variant = _read_checked(journal)
		if not checked is Dictionary:
			return false
		marks = checked
	elif DirAccess.dir_exists_absolute(journal):
		return false
	var digest := "f".repeat(64)
	for path: String in paths:
		if path.is_empty() or marks.has(path):
			return false
		marks[path] = {"now": digest, "next": digest}
	return _encode(marks).to_utf8_buffer().size() <= MAX_BYTES


## Forgets [param path] (the save was deleted on purpose).
static func forget(path: String, journal: String = PATH) -> void:
	var marks := _read(journal)
	if marks.erase(path):
		_write(marks, journal)


## The fingerprints by file; empty when the journal is missing, too big, edited or unsigned.
static func _read(journal: String) -> Dictionary:
	var checked: Variant = _read_checked(journal)
	return checked as Dictionary if checked is Dictionary else {}


static func _read_checked(journal: String) -> Variant:
	var file := FileAccess.open(journal, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return null
	var root: Variant = DataConvert.parse_json(file.get_as_text())
	if not root is Dictionary:
		return null
	var data: Dictionary = root
	var marks: Variant = data.get("marks")
	if DataConvert.to_int(data.get("version")) != VERSION or not marks is Dictionary:
		return null
	if not Seal.verify(JSON.stringify(marks), data.get("signature")):
		return null
	return marks


static func _write(marks: Dictionary, journal: String) -> Error:
	return CampaignFile.write_checkpoint(_encode(marks), journal)


static func _encode(marks: Dictionary) -> String:
	# Sign what a reader will parse back: JSON.stringify sorts the keys of both.
	var canonical: Variant = JSON.parse_string(JSON.stringify(marks))
	return (
		JSON
		. stringify(
			{
				"version": VERSION,
				"marks": canonical,
				"signature": Seal.signature_of(JSON.stringify(canonical)),
			}
		)
	)
