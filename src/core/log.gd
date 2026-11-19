extends Node
## Project-wide logger (autoload "Log").
## - Levels with a runtime threshold; channels name the subsystem ("sim", "data", "ui"...).
## - Everything printed by the engine (our lines, push_error, script errors, crashes in
##   scripts) is captured by an engine Logger and written to user://logs/ with rotation.
## - Thread-safe: the engine may log from any thread.
## Simulation code must NOT use this: SimWorld collects `diagnostics`, the view forwards them.

enum Level { DEBUG, INFO, WARN, ERROR }

const LOG_DIR: String = "user://logs"
const KEEP_FILES: int = 5

var min_level: Level = Level.DEBUG if OS.is_debug_build() else Level.INFO
var error_count: int = 0
var log_path: String = ""

var _sink: FileSink


func _enter_tree() -> void:
	_sink = FileSink.new()
	log_path = _sink.open(LOG_DIR, KEEP_FILES)
	OS.add_logger(_sink)
	info(
		"app",
		(
			"%s %s | Godot %s | %s | debug=%s"
			% [
				ProjectSettings.get_setting("application/config/name"),
				ProjectSettings.get_setting("application/config/version", "dev"),
				Engine.get_version_info()["string"],
				OS.get_name(),
				OS.is_debug_build()
			]
		)
	)
	info("app", "log file: %s" % ProjectSettings.globalize_path(log_path))


func _exit_tree() -> void:
	if _sink != null:
		OS.remove_logger(_sink)
		_sink.close()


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
	var _file: FileAccess
	var _mutex: Mutex = Mutex.new()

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
			_file.store_line("%s %s" % [Time.get_time_string_from_system(), text])
			_file.flush()
		_mutex.unlock()

	func _rotate(dir: String, keep: int) -> void:
		var files := Array(DirAccess.get_files_at(dir)).filter(
			func(f: String) -> bool: return f.begins_with("black_day_") and f.ends_with(".log")
		)
		files.sort()
		while files.size() >= keep:
			DirAccess.remove_absolute(dir.path_join(str(files.pop_front())))
