extends TestCase
## The log file (Log.FileSink): a line repeated back to back is written once with its count, a
## file stops growing at its size limit, and the session mark tells a crash from a clean exit.

const LOG_SCRIPT := preload("res://src/core/log.gd")
const DIR: String = "user://log-sink-test"


func _lines(path: String) -> PackedStringArray:
	return FileAccess.get_file_as_string(path).strip_edges().split("\n")


func test_repeated_lines_are_counted_not_copied() -> void:
	var sink: Logger = LOG_SCRIPT.FileSink.new()
	var path: String = sink.call(&"open", DIR, 3)
	for _i in 50:
		sink.call(&"_append", "same error")
	sink.call(&"_append", "another line")
	sink.call(&"close")
	var lines := _lines(path)
	assert_eq(lines.size(), 3, "\n".join(lines))
	assert_true(lines[0].ends_with("same error"))
	assert_true(lines[1].contains("repeated 49 more times"), lines[1])
	assert_true(lines[2].ends_with("another line"))


func test_file_stops_at_its_size_limit() -> void:
	var sink: Logger = LOG_SCRIPT.FileSink.new()
	sink.set(&"max_bytes", 400)
	var path: String = sink.call(&"open", DIR, 3)
	for i in 100:
		sink.call(&"_append", "line %d with some padding text" % i)
	sink.call(&"close")
	var text := FileAccess.get_file_as_string(path)
	assert_true(text.length() < 600, "stopped near the limit: %d" % text.length())
	assert_true(text.contains("log size limit reached"))


func test_old_logs_rotate_away() -> void:
	var dir := DIR + "-rotate"
	for i in 4:
		var sink: Logger = LOG_SCRIPT.FileSink.new()
		var path: String = sink.call(&"open", dir, 2)
		sink.call(&"close")
		# Distinct names: the stamp has one-second precision.
		var named := dir.path_join("black_day_0%d.log" % i)
		DirAccess.rename_absolute(
			ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(named)
		)
	var logs := Array(DirAccess.get_files_at(dir)).filter(
		func(file: String) -> bool: return file.ends_with(".log")
	)
	assert_true(logs.size() <= 2, str(logs))


func test_session_mark_and_device_line() -> void:
	assert_true(FileAccess.file_exists(LOG_SCRIPT.SESSION_MARK), "a running game holds the mark")
	assert_true(Log.device_line().begins_with("device: "))
	assert_true(Log.device_line().contains(OS.get_name()))
