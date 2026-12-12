class_name ReportBundle
extends RefCounted
## Packs a bug report (BugReport.save) and the game's log folder into one gzip'd JSON for the
## report relay (tools/report_relay, docs/release/REPORTS.md). Every text is scrubbed of the
## player's home folder and account name; every log and the whole bundle are capped, so a report
## never grows without bound and never carries more than the game itself wrote.

const SCHEMA: int = 1
const LOG_DIR: String = "user://logs"
## The newest session logs that go with a report (the logger keeps 5).
const MAX_LOGS: int = 5
## The tail of each log that goes with a report.
const MAX_LOG_BYTES: int = 512 * 1024
## A packed bundle above this is not sent; the relay refuses bigger bodies too.
const MAX_PACKED_BYTES: int = 1536 * 1024
const INSTALL_ID_PATH: String = "user://install-id"


## The bundle for the report at [param report_path]; empty when the report cannot be read.
static func build(report_path: String, log_dir: String = LOG_DIR) -> Dictionary:
	var parsed: Variant = DataConvert.parse_json(_read_text(report_path, 4 * 1024 * 1024))
	if not parsed is Dictionary:
		return {}
	var report: Dictionary = parsed
	var logs := read_logs(log_dir, MAX_LOGS, MAX_LOG_BYTES)
	if not logs.is_empty():
		report.erase("log_tail")  # the same lines travel in full with the logs
	var problems: Array = report.get("problems", [])
	return {
		"schema": SCHEMA,
		"build": BugReport.build_version(),
		"created": Time.get_datetime_string_from_system(true),
		"install": install_id(),
		"summary": scrub(str(problems[0]) if not problems.is_empty() else "report"),
		"device": device(),
		"report": JSON.parse_string(scrub(JSON.stringify(report))),
		"logs": logs,
	}


## The gzip'd JSON of [param bundle], dropping the oldest logs, then halving every log, until it
## fits [param limit]. Empty when even the bare report does not fit.
static func pack(bundle: Dictionary, limit: int = MAX_PACKED_BYTES) -> PackedByteArray:
	if bundle.is_empty():
		return PackedByteArray()
	var trimmed := bundle.duplicate(true)
	for _attempt in 12:
		var packed := JSON.stringify(trimmed).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
		if packed.size() <= limit:
			return packed
		var logs: Dictionary = trimmed.get("logs", {})
		if logs.is_empty():
			break
		trimmed["logs"] = _shrink(logs)
	return PackedByteArray()


## The newest [param count] log files of [param dir] by name, each cut to its last
## [param max_bytes] (from a line start) and scrubbed.
static func read_logs(dir: String, count: int, max_bytes: int) -> Dictionary:
	if not DirAccess.dir_exists_absolute(dir):
		return {}
	var names := Array(DirAccess.get_files_at(dir)).filter(
		func(file: String) -> bool: return file.ends_with(".log")
	)
	names.sort()
	names.reverse()
	var logs := {}
	for file: String in names.slice(0, count):
		logs[file] = scrub(_read_text(dir.path_join(file), max_bytes))
	return logs


## [param text] without the player's home folder or account name (replaced by "~").
static func scrub(text: String) -> String:
	var result := text
	for secret in private_strings():
		result = result.replace(secret, "~")
	return result


## Folder and account names that would identify the player, longest first.
static func private_strings() -> PackedStringArray:
	var found := PackedStringArray()
	for variable: String in ["HOME", "USERPROFILE"]:
		var home := OS.get_environment(variable).rstrip("/\\")
		if home.length() > 3:
			found.append(home)
			found.append(home.replace("\\", "/"))
	for variable: String in ["USER", "USERNAME"]:
		var account := OS.get_environment(variable)
		if account.length() > 1:
			for separator: String in ["/", "\\"]:
				found.append(separator + account + separator)
	return found


## What a report says about the machine: no serial numbers, accounts or other identifiers.
static func device() -> Dictionary:
	var screen := DisplayServer.screen_get_size()
	var drawn := DisplayServer.get_name() != "headless"
	return {
		"os": OS.get_name(),
		"os_version": OS.get_version(),
		"model": OS.get_model_name(),
		"locale": OS.get_locale(),
		"cores": OS.get_processor_count(),
		"gpu": RenderingServer.get_video_adapter_name() if drawn else "",
		"renderer": RenderingServer.get_current_rendering_method() if drawn else "",
		"screen": "%dx%d" % [screen.x, screen.y],
		"debug_build": OS.is_debug_build(),
	}


## A random id made once per installation: it groups reports from one copy of the game and says
## nothing about who or where the player is.
static func install_id(path: String = INSTALL_ID_PATH) -> String:
	var known := _read_text(path, 64).strip_edges()
	if known.length() == 32 and known.is_valid_hex_number():
		return known
	var made := Crypto.new().generate_random_bytes(16).hex_encode()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(made)
	return made


static func _shrink(logs: Dictionary) -> Dictionary:
	var names := logs.keys()
	names.sort()
	if names.size() > 1:
		var fewer := logs.duplicate()
		fewer.erase(names[0])  # the oldest session first
		return fewer
	var only := str(names[0])
	var text := str(logs[only])
	return {only: text.substr(text.length() >> 1)}


## The last [param max_bytes] of a file as text, starting on a whole line; "" when unreadable.
static func _read_text(path: String, max_bytes: int) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var length := file.get_length()
	var start := maxi(0, length - max_bytes)
	file.seek(start)
	var bytes := file.get_buffer(length - start)
	if start > 0:
		var line_end := bytes.find(10)
		bytes = bytes.slice(line_end + 1) if line_end >= 0 else PackedByteArray()
	return bytes.get_string_from_utf8()
