extends RefCounted
## Temporary QA diagnostic. Each marker is written through to a file independent
## of Godot's stdout/log sinks. No output unless an absolute path is requested.

const SWITCH := "--bench-startup-trace="
static var _checked := false
static var _path := ""


static func enabled() -> bool:
	if not _checked:
		_checked = true
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with(SWITCH):
				var path := arg.trim_prefix(SWITCH)
				if path.is_absolute_path() and path.get_extension() == "trace":
					_path = path
				break
	return not _path.is_empty()


static func mark(stage: String) -> void:
	if not enabled():
		return
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(_path) else FileAccess.WRITE
	var file := FileAccess.open(_path, mode)
	if file != null:
		file.seek_end()
		file.store_line("%d %s" % [Time.get_ticks_msec(), stage])
		file.flush()
		file.close()
