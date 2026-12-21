class_name BugReport
extends RefCounted
## Saves everything needed to reproduce a problem: the replay (seed + setup + commands),
## the problems seen, the tick, and the path of the current log file.
## Reproduce with: godot --headless -s res://tools/replay_run.gd -- --file=<report.json>

const REPORT_DIR: String = "user://reports"
## The folder in Downloads that gets a copy of each report on Android.
const SHARED_FOLDER: String = "Black Day"


## Returns the saved file path, or "" on failure (which is logged).
static func save(
	replay: Replay,
	tick: int,
	problems: PackedStringArray,
	log_path: String,
	settings: Dictionary = {},
	performance: Dictionary = {},
	manual: Dictionary = {}
) -> String:
	DirAccess.make_dir_recursive_absolute(REPORT_DIR)
	replay.build = build_version()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var seq := "-flight" if not manual.is_empty() else ""
	var path := REPORT_DIR.path_join(
		(
			"report_%s_seed%d_t%d%s.json"
			% [
				stamp,
				DataConvert.to_int(manual.get("seed", replay.rng_seed)),
				DataConvert.to_int(manual.get("tick", tick)),
				seq
			]
		)
	)
	var data := {
		"version": build_version(),
		"created": Time.get_datetime_string_from_system(),
		"tick": DataConvert.to_int(manual.get("tick", tick)),
		"problems": Array(problems),
		"log_file": ProjectSettings.globalize_path(log_path) if log_path != "" else "",
		"replay": replay.to_dict() if manual.is_empty() else manual["replay"],
		"settings": settings if manual.is_empty() else manual["settings"],
		"log_tail": _tail(log_path),
	}
	if not performance.is_empty():
		data["performance"] = performance
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error(
			"bug report: cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())]
		)
		return ""
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	var witness: Variant = performance.get("f9_comparison")
	if witness is Dictionary:
		F9Comparison.write_summary(path.get_basename() + "_perf.txt", witness as Dictionary)
	return path


## On Android the game's own folder is private, so the player could not send a report from
## there: a copy goes to Downloads/Black Day. [param folder] overrides the target (tests).
## Returns the copy's path, or "" where there is none (desktop, or the copy failed).
static func share_copy(path: String, folder: String = "") -> String:
	var target := folder
	if target.is_empty():
		if not OS.has_feature("android"):
			return ""
		var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		if downloads.is_empty():
			return ""
		target = downloads.path_join(SHARED_FOLDER)
	DirAccess.make_dir_recursive_absolute(target)
	var copy := target.path_join(path.get_file())
	var error := DirAccess.copy_absolute(ProjectSettings.globalize_path(path), copy)
	if error != OK:
		Log.warn("report", "cannot copy the report to %s (%s)" % [copy, error_string(error)])
		return ""
	var summary := path.get_basename() + "_perf.txt"
	if FileAccess.file_exists(summary):
		DirAccess.copy_absolute(
			ProjectSettings.globalize_path(summary), target.path_join(summary.get_file())
		)
	return copy


## Accepts either a bug report or a bare replay JSON. Warns when the replay was recorded by
## another game version: the simulation only reproduces exactly on the same build.
static func load_replay(path: String) -> Replay:
	if not FileAccess.file_exists(path):
		push_error("replay file not found: %s" % path)
		return null
	var parsed: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		push_error("replay file is not a JSON object: %s" % path)
		return null
	var data: Dictionary = parsed
	var raw: Dictionary = data
	if data.has("replay") and data["replay"] is Dictionary:
		raw = data["replay"]
	var replay := Replay.from_dict(raw)
	if replay == null:
		return null
	if replay.build.is_empty():
		replay.build = str(data.get("version", ""))
	var current := build_version()
	if replay.build != current:
		push_warning(
			(
				"replay recorded by build '%s', running '%s': the battle may play out differently"
				% [replay.build if not replay.build.is_empty() else "unknown", current]
			)
		)
	return replay


static func build_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", "dev"))


static func _tail(path: String) -> String:
	if path.is_empty():
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	file.seek(maxi(0, file.get_length() - 96 * 1024))
	return file.get_buffer(96 * 1024).get_string_from_utf8()
