extends RefCounted
## Explicit recovery for a stale/unreadable strategic prologue tactical file.
## The current signed story profile and its anti-rollback mark stay intact.
## No general BattleSave/SaveJournal rule is changed.

const ARCHIVE_ROOT := "user://strategic-prologue-recovery"
const PROFILE_MAX := 512 * 1024
const CHANGED := "The save changed since this warning. Reopen the expedition and try again."
const UNPRESERVED := "The previous battle record could not be preserved. Restart was not started."
const ARCHIVED_REFUSED := "The battle record is kept in recovery storage, but restart was refused."


static func _is_link(path: String) -> bool:
	var directory := DirAccess.open(path.get_base_dir())
	return directory != null and directory.is_link(path.get_file())


static func tactical_fingerprint(path: String) -> String:
	if _is_link(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > BattleSave.MAX_BYTES:
		return ""
	var raw := file.get_buffer(file.get_length())
	if raw.size() != file.get_length():
		return ""
	return _fingerprint(raw)


static func _fingerprint(raw: PackedByteArray) -> String:
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK:
		return ""
	# Godot's update(empty) returns FAILED and logs an engine error. An empty
	# interrupted tactical file is still evidence and has a valid SHA-256.
	if not raw.is_empty() and hash.update(raw) != OK:
		return ""
	return hash.finish().hex_encode()


## Signed profile binding; do not infer a preparation from an unreadable tactical
## replay or a changed in-memory state. The latest mark is already required by
## StoryFlow for the isolated strategic profile.
static func _profile(story: StoryFlow, db: GameDB) -> Dictionary:
	if story == null or not story.strategic_prologue or db == null or story.profile == null:
		return {}
	var run := story.profile.name
	var path := StrategicExpeditionCatalog.profile_path(run)
	if path.is_empty() or _is_link(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > PROFILE_MAX:
		return {}
	var raw := file.get_buffer(file.get_length())
	if raw.size() != file.get_length():
		return {}
	var content := raw.get_string_from_utf8()
	var restored := StoryCodec.decode(content, db)
	if (
		restored == null
		or restored.name != run
		or not restored.strategic_prologue
		or not restored.strategic_receipt.is_empty()
		or not SaveJournal.is_latest(path, content)
	):
		return {}
	var fingerprint := _fingerprint(raw)
	if fingerprint.is_empty():
		return {}
	var state := restored.battle
	var preparation := (
		state != null
		and state.can_manage()
		and state.strategic_prologue
		and not state.story_id.is_empty()
		and story.profile.battle != null
		and StoryCodec.encode(restored) == StoryCodec.encode(story.profile)
		and state.story_id == story.unfinished()
	)
	return {
		"run": run,
		"profile_sha": fingerprint,
		"mission": state.story_id if state != null else "",
		"day": state.day if state != null else 0,
		"phase": int(state.phase) if state != null else -1,
		"preparation": preparation,
	}


## An offer is only presentation data and a fingerprint, not a reservation.
## Empty/oversized/unreadable source cannot be archived safely by this reader.
static func plan(story: StoryFlow, db: GameDB, reason: String, observed_sha: String) -> Dictionary:
	var profile := _profile(story, db)
	if profile.is_empty():
		return {"reason": reason, "profile_ok": false, "can_restart": false}
	var run := str(profile["run"])
	var source := StoryFlow.strategic_battle_path(run)
	var current := tactical_fingerprint(source)
	var matches := not current.is_empty() and current == observed_sha
	profile["reason"] = (
		"changed" if not observed_sha.is_empty() and current != observed_sha else reason
	)
	profile["profile_ok"] = true
	profile["tactical_sha"] = current
	profile["can_restart"] = matches and DataConvert.to_bool(profile["preparation"])
	return profile


static func _matches(story: StoryFlow, db: GameDB, offered: Dictionary) -> bool:
	if not DataConvert.to_bool(offered.get("can_restart", false)):
		return false
	var profile := _profile(story, db)
	if profile.is_empty() or not DataConvert.to_bool(profile["preparation"]):
		return false
	for key: String in ["run", "profile_sha", "mission", "day", "phase"]:
		if profile[key] != offered.get(key):
			return false
	return true


## Reserve a private, nonselectable destination directory. It is created only
## after confirmation, not on reading the slot or presenting a warning.
static func _reserve_archive(run: String, fingerprint: String) -> String:
	var root := ARCHIVE_ROOT.path_join(run)
	if _is_link(ARCHIVE_ROOT) or _is_link(root):
		return ""
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root)) != OK:
		return ""
	var crypto := Crypto.new()
	for attempt in 8:
		var suffix := crypto.generate_random_bytes(8).hex_encode()
		if suffix.length() != 16:
			continue
		var folder := root.path_join(fingerprint.left(16) + "-" + suffix)
		if FileAccess.file_exists(folder) or DirAccess.dir_exists_absolute(folder):
			continue
		var error := DirAccess.make_dir_absolute(ProjectSettings.globalize_path(folder))
		if error == OK:
			return folder.path_join("battle.json")
		if error != ERR_ALREADY_EXISTS:
			return ""
	return ""


static func _rename(source: String, destination: String) -> Error:
	return DirAccess.rename_absolute(
		ProjectSettings.globalize_path(source), ProjectSettings.globalize_path(destination)
	)


## Only the explicit confirmed action may relocate a tactical file. Moving the
## exact original within user:// is the commit point; a crash after the move
## retains the archive and the unchanged signed preparation. No new save or
## anti-rollback mark is written here. This is not a multi-process writer lock.
static func preserve(story: StoryFlow, db: GameDB, offered: Dictionary) -> Dictionary:
	if not _matches(story, db, offered):
		return {"problem": CHANGED}
	var run := str(offered["run"])
	var source := StoryFlow.strategic_battle_path(run)
	var expected := str(offered.get("tactical_sha", ""))
	if expected.is_empty() or tactical_fingerprint(source) != expected:
		return {"problem": CHANGED}
	var archive := _reserve_archive(run, expected)
	if archive.is_empty():
		return {"problem": UNPRESERVED}
	return _commit_archive(story, db, offered, source, archive, expected)


static func _commit_archive(
	story: StoryFlow,
	db: GameDB,
	offered: Dictionary,
	source: String,
	archive: String,
	expected: String
) -> Dictionary:
	# Recheck after directory creation and before moving anything. Destination
	# is a newly created unique directory, never a prior battle or archive.
	if (
		not _matches(story, db, offered)
		or tactical_fingerprint(source) != expected
		or FileAccess.file_exists(archive)
		or DirAccess.dir_exists_absolute(archive)
	):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(archive.get_base_dir()))
		return {"problem": CHANGED}
	if _rename(source, archive) != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(archive.get_base_dir()))
		return {"problem": UNPRESERVED}
	if (
		tactical_fingerprint(archive) == expected
		and not FileAccess.file_exists(source)
		and not DirAccess.dir_exists_absolute(source)
		and _matches(story, db, offered)
	):
		return {"ok": true, "archive": archive, "mission": offered["mission"]}
	# Unexpected change after the move: fail closed and retain the archive.
	# Renaming it back could overwrite a new source from another process between
	# checking existence and renaming. Never issue such a rollback write.
	return {"problem": ARCHIVED_REFUSED, "archive": archive}
