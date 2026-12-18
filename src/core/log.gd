extends Node
## Project-wide logger (autoload "Log").
## - Levels with a runtime threshold; channels name the subsystem ("sim", "data", "ui"...).
## - Everything printed by the engine (our lines, push_error, script errors, crashes in
##   scripts) is captured by an engine Logger and written to user://logs/ with rotation.
## - Thread-safe: the engine may log from any thread.
## - A runaway error loop cannot fill the disk: a line repeated back to back is written once
##   with its count, and a file stops growing at MAX_FILE_BYTES.
## - A session that ends without a clean exit (a crash, the process killed) is noticed on the
##   next start: [member previous_crash], offered as a bug report.
## Simulation code must NOT use this: SimWorld collects `diagnostics`, the view forwards them.

enum Level { DEBUG, INFO, WARN, ERROR }

const StartupTrace = preload("res://src/core/bench/bench_startup_trace.gd")
const LOG_DIR: String = "user://logs"
const KEEP_FILES: int = 5
const MAX_FILE_BYTES: int = 8 * 1024 * 1024
## Present while the game runs; left behind by a session that did not exit cleanly.
const SESSION_MARK: String = "user://logs/session.running"

var min_level: Level = Level.DEBUG if OS.is_debug_build() else Level.INFO
var error_count: int = 0
var log_path: String = ""
## True when the previous session ended without a clean exit (read with take_previous_crash).
var previous_crash: bool = false

var _sink: FileSink


func _enter_tree() -> void:
	StartupTrace.mark("log.enter")
	_sink = FileSink.new()
	log_path = _sink.open(LOG_DIR, KEEP_FILES)
	StartupTrace.mark("log.file_open")
	OS.add_logger(_sink)
	StartupTrace.mark("log.sink_installed")
	previous_crash = FileAccess.file_exists(SESSION_MARK)
	_mark_session(true)
	StartupTrace.mark("log.session_marked")
	info(
		"app",
		(
			"%s %s | Godot %s | %s | debug=%s | commit=%s"
			% [
				ProjectSettings.get_setting("application/config/name"),
				ProjectSettings.get_setting("application/config/version", "dev"),
				Engine.get_version_info()["string"],
				OS.get_name(),
				OS.is_debug_build(),
				BuildIdentity.commit(),
			]
		)
	)
	info("app", "log file: %s" % ProjectSettings.globalize_path(log_path))
	StartupTrace.mark("log.device_query")
	info("app", device_line())
	StartupTrace.mark("log.device_reported")
	if previous_crash:
		warn("app", "the previous session ended without a clean exit (crash or killed)")


func _exit_tree() -> void:
	_mark_session(false)
	if _sink != null:
		OS.remove_logger(_sink)
		_sink.close()


## App life on phones: a paused app may be killed by the system without a crash, so the session
## mark is lifted while paused. Low memory warnings go to the log (they explain later kills).
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			info("app", "paused")
			_mark_session(false)
		NOTIFICATION_APPLICATION_RESUMED:
			info("app", "resumed")
			_mark_session(true)
		NOTIFICATION_OS_MEMORY_WARNING:
			warn("app", "the system reports low memory")


## The previous session's crash, once (the HUD offers to send a report about it).
func take_previous_crash() -> bool:
	var crashed := previous_crash
	previous_crash = false
	return crashed


## The machine in one line for the log header: no serial numbers or accounts.
static func device_line() -> String:
	var drawn := DisplayServer.get_name() != "headless"
	var screen := DisplayServer.screen_get_size() if drawn else Vector2i.ZERO
	return (
		"device: %s | %s %s | %d cores | screen %dx%d | locale %s"
		% [
			OS.get_model_name(),
			OS.get_name(),
			OS.get_version(),
			OS.get_processor_count(),
			screen.x,
			screen.y,
			OS.get_locale(),
		]
	)


func _mark_session(running: bool) -> void:
	if not running:
		if FileAccess.file_exists(SESSION_MARK):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_MARK))
		return
	var file := FileAccess.open(SESSION_MARK, FileAccess.WRITE)
	if file != null:
		file.store_string(Time.get_datetime_string_from_system())


func debug(channel: String, message: String) -> void:
	_write(Level.DEBUG, channel, message)


func info(channel: String, message: String) -> void:
	_write(Level.INFO, channel, message)


func warn(channel: String, message: String) -> void:
	_write(Level.WARN, channel, message)


func error(channel: String, message: String) -> void:
	_write(Level.ERROR, channel, message)


func _write(level: Level, channel: String, message: String) -> void:
	if level < min_level:
		return
	var line := "[%s] [%s] %s" % [Level.keys()[level], channel, message]
	match level:
		Level.ERROR:
			error_count += 1
			push_error(line)
		Level.WARN:
			push_warning(line)
		_:
			print(line)


## Engine-level sink: receives every message and error, writes them to a rotating file.
class FileSink:
	extends Logger
	var max_bytes: int = MAX_FILE_BYTES
	var _file: FileAccess
	var _mutex: Mutex = Mutex.new()
	var _bytes: int = 0
	var _last: String = ""
	var _repeats: int = 0

	func open(dir: String, keep: int) -> String:
		DirAccess.make_dir_recursive_absolute(dir)
		_rotate(dir, keep)
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		var path := dir.path_join("black_day_%s.log" % stamp)
		_file = FileAccess.open(path, FileAccess.WRITE)
		return path if _file != null else ""

	func close() -> void:
		_mutex.lock()
		if _file != null:
			_flush_repeats()
			_file.close()
			_file = null
		_mutex.unlock()

	func _log_message(message: String, is_error: bool) -> void:
		_append(("E " if is_error else "  ") + message.strip_edges(false, true))

	# gdlint: ignore=function-arguments-number
	func _log_error(
		function: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		_editor_notify: bool,
		error_type: int,
		script_backtraces: Array[ScriptBacktrace]
	) -> void:
		var kind: String = ["ERROR", "WARNING", "SCRIPT ERROR", "SHADER ERROR"][clampi(
			error_type, 0, 3
		)]
		var text := "%s: %s %s\n    at %s (%s:%d)" % [kind, code, rationale, function, file, line]
		for backtrace in script_backtraces:
			text += "\n" + backtrace.format(4)
		_append(text)

	func _append(text: String) -> void:
		_mutex.lock()
		if _file != null:
			if text == _last:
				_repeats += 1
			else:
				_flush_repeats()
				_last = text
				_store(text)
		_mutex.unlock()

	func _flush_repeats() -> void:
		if _repeats > 0:
			_store("  (the line above repeated %d more times)" % _repeats)
			_repeats = 0

	func _store(text: String) -> void:
		if _bytes > max_bytes:
			return
		var line := "%s %s" % [Time.get_time_string_from_system(), text]
		_bytes += line.length() + 1
		if _bytes > max_bytes:
			line = "log size limit reached: later lines are dropped"
		_file.store_line(line)
		_file.flush()

	func _rotate(dir: String, keep: int) -> void:
		var files := Array(DirAccess.get_files_at(dir)).filter(
			func(f: String) -> bool: return f.begins_with("black_day_") and f.ends_with(".log")
		)
		files.sort()
		while files.size() >= keep:
			DirAccess.remove_absolute(dir.path_join(str(files.pop_front())))
