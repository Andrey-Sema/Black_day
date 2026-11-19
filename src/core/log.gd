extends Node
## Project-wide logger (autoload "Log").
## Simulation code must NOT use this: sim stays free of autoloads so it runs in headless tests.

enum Level { DEBUG, INFO, WARN, ERROR }

var min_level: Level = Level.DEBUG if OS.is_debug_build() else Level.INFO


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
			push_error(line)
		Level.WARN:
			push_warning(line)
		_:
			print(line)
