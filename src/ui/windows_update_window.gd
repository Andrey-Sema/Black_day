class_name WindowsUpdateWindow
extends AcceptDialog
## Only the title menu opens this dialog. The helper prepares a checked package while the game
## is still open; the game closes only when the package is ready to replace its own binaries.

const DIALOG_SIZE := Vector2i(460, 176)
const HELPER: String = "BlackDayUpdater.exe"
const WORK_ROOT: String = "user://windows-updates"
const STATUS: Array[String] = ["installed", "failed", "latest", "ahead"]
const FILES: Array[String] = [
	HELPER,
	"failed.txt",
	"latest.txt",
	"ahead.txt",
	"installed.txt",
	"ready.txt",
	"downloading.txt",
	"cancel.txt",
	"release.zip"
]

var _stage: String = ""
var _pid: int = -1
var _timer := Timer.new()


static func offered() -> bool:
	return OS.has_feature("windows") and not OS.has_feature("editor")


func _ready() -> void:
	unresizable = true
	exclusive = true
	dialog_autowrap = true
	get_label().vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_timer.wait_time = 0.25
	_timer.timeout.connect(_poll)
	add_child(_timer)
	confirmed.connect(_cancel)
	canceled.connect(_cancel)


func open() -> void:
	if not offered() or _pid > 0:
		return
	title = tr("Update Black Day")
	_cleanup_finished()
	var exe := OS.get_executable_path()
	var helper := exe.get_base_dir().path_join(HELPER)
	if not FileAccess.file_exists(helper):
		_show_message("The Windows updater is missing. Extract the complete Windows package.")
		return
	_stage = WORK_ROOT.path_join("update-" + Crypto.new().generate_random_bytes(16).hex_encode())
	var folder := ProjectSettings.globalize_path(_stage)
	var worker := folder.path_join(HELPER)
	if (
		DirAccess.make_dir_recursive_absolute(folder) != OK
		or DirAccess.copy_absolute(helper, worker) != OK
	):
		_stage = ""
		_show_message("Could not start the update. Your game was not changed.")
		return
	var version := _installed_version()
	_pid = OS.create_process(worker, [exe, version, str(OS.get_process_id()), "windows-x64"], false)
	if _pid <= 0:
		_stage = ""
		_show_message("Could not start the update. Your game was not changed.")
		return
	dialog_text = _caption("checking", "")
	ok_button_text = tr("Cancel")
	popup_centered_clamped(DIALOG_SIZE, 0.92)
	_timer.start()


func _poll() -> void:
	if not visible or _pid < 0:
		return
	for state: String in ["failed", "latest", "ahead"]:
		var path := _stage.path_join(state + ".txt")
		if FileAccess.file_exists(path):
			var value := FileAccess.get_file_as_string(path).strip_edges()
			if state == "failed":
				Log.info("update", value)
			_finish(_caption(state, value))
			return
	var ready := _stage.path_join("ready.txt")
	if FileAccess.file_exists(ready):
		dialog_text = tr("Update verified. Restarting Black Day…")
		_timer.stop()
		get_tree().quit()
		return
	var loading := _stage.path_join("downloading.txt")
	if FileAccess.file_exists(loading):
		dialog_text = _caption("downloading", FileAccess.get_file_as_string(loading).strip_edges())
	if not OS.is_process_running(_pid):
		# Read markers once more next tick: the helper may exit between the previous read
		# and this process check.
		_timer.stop()
		_check_exit.call_deferred()


func _check_exit() -> void:
	if _pid <= 0 or not visible:
		return
	for state: String in ["failed", "latest", "ahead"]:
		var path := _stage.path_join(state + ".txt")
		if FileAccess.file_exists(path):
			var details := FileAccess.get_file_as_string(path).strip_edges()
			if state == "failed":
				Log.info("update", details)
			_finish(_caption(state, details))
			return
	_finish(_caption("failed", ""))


static func _installed_version() -> String:
	return str(ProjectSettings.get_setting("application/config/version", ""))


func _caption(state: String, version: String) -> String:
	var installed := tr("Installed version: %s") % _installed_version()
	var published := tr("Windows update channel: %s") % version
	match state:
		"latest":
			return "%s\n\n%s\n%s" % [tr("No update needed."), installed, published]
		"ahead":
			return (
				"%s\n\n%s\n%s"
				% [tr("Installed build is newer. No downgrade needed."), installed, published]
			)
		"downloading":
			return (
				"%s\n\n%s\n%s" % [tr("Downloading and verifying the update…"), installed, published]
			)
		"checking":
			return "%s\n\n%s" % [tr("Checking the Windows release channel…"), installed]
	return (
		"%s\n\n%s"
		% [tr("Could not check or download the update. Your game was not changed."), installed]
	)


func _show_message(key: String) -> void:
	dialog_text = "%s\n\n%s" % [tr(key), tr("Installed version: %s") % _installed_version()]
	ok_button_text = tr("OK")
	popup_centered_clamped(DIALOG_SIZE, 0.92)


func _finish(message: String) -> void:
	_timer.stop()
	_pid = -1
	_stage = ""
	dialog_text = message
	ok_button_text = tr("OK")


func _cancel() -> void:
	if _pid > 0 and not _stage.is_empty():
		var cancel := FileAccess.open(_stage.path_join("cancel.txt"), FileAccess.WRITE)
		if cancel != null:
			cancel.store_string("cancel")
			cancel.close()
	_timer.stop()
	_pid = -1
	_stage = ""


func _cleanup_finished() -> void:
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(WORK_ROOT)):
		return
	var expression := RegEx.create_from_string("^update-[a-f0-9]{32}$")
	for name: String in DirAccess.get_directories_at(WORK_ROOT):
		if expression.search(name) == null:
			continue
		var dir := WORK_ROOT.path_join(name)
		var parent := DirAccess.open(WORK_ROOT)
		if parent == null or parent.is_link(name):
			continue
		var finished := false
		for state: String in STATUS:
			finished = finished or FileAccess.file_exists(dir.path_join(state + ".txt"))
		if not finished:
			continue
		for file: String in FILES:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(file)))
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
