class_name IntegrityGuard
extends Node
## Autoload "Integrity": watches the running game for cheat tools without touching gameplay.
## - Findings are strong signs that someone tampers with this process: a debugger attached,
##   Frida or Xposed hooks loaded, a speed hack, a repackaged APK, the game run inside another
##   app (virtual space), a memory editor running next to it. While any is present, battles earn
##   no achievements or records and the campaign turns unverified (docs/ANTICHEAT.md). The
##   game itself plays on: nothing is blocked or deleted.
## - Notes are facts honest players have too (a rooted phone, an emulator): logged only.
## Checks run on a worker thread every CHECK_PERIOD_SEC; the speed probe costs two clock reads
## a frame. Headless runs (tests, record verification) are not watched.

const FIRST_CHECK_SEC: float = 5.0
const CHECK_PERIOD_SEC: float = 45.0
const PACKAGE_SETTING: String = "black_day/integrity/android_package"
const DIAGNOSTICS: StringName = &"NativeDiagnostics"
const SIGNERS_SETTING: String = "black_day/integrity/android_signers"

var findings: PackedStringArray = []
var notes: PackedStringArray = []
var watching: bool = DisplayServer.get_name() != "headless"

var _mutex := Mutex.new()
var _task: int = -1
var _next_check_usec: int = 0
var _speed := IntegrityProbes.SpeedProbe.new()
var _signer_checked: bool = false
var _library_checked: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_next_check_usec = Time.get_ticks_usec() + int(FIRST_CHECK_SEC * 1000000.0)
	# Said in headless runs too: the packaging check reads it (package.yml).
	if OS.get_name() == "Windows" and ClassDB.class_has_method(DIAGNOSTICS, &"shielded"):
		var native: Object = ClassDB.instantiate(DIAGNOSTICS)
		var closed: bool = native.call(&"shielded")
		_note("process memory is %s to other programs" % ("closed" if closed else "open"))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _process(_delta: float) -> void:
	if not watching:
		return
	var now := Time.get_ticks_usec()
	var ratio := _speed.sample(now, Time.get_unix_time_from_system())
	if ratio > 0.0:
		report("speed hack: the game clock runs %.2fx the system clock" % ratio)
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _task < 0 and now >= _next_check_usec:
		_next_check_usec = now + int(CHECK_PERIOD_SEC * 1000000.0)
		_task = WorkerThreadPool.add_task(_scan, false, "integrity scan")


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_RESUMED]:
		_speed.reset()


## True while nothing tampers with the running game.
func is_clean() -> bool:
	_mutex.lock()
	var clean := findings.is_empty()
	_mutex.unlock()
	return clean


## Records a finding once and logs it (any thread).
func report(finding: String) -> void:
	_mutex.lock()
	var known := finding in findings
	if not known:
		findings.append(finding)
	_mutex.unlock()
	if not known:
		Log.warn("integrity", finding + ": this session earns no achievements or records")


func _note(text: String) -> void:
	_mutex.lock()
	var known := text in notes
	if not known:
		notes.append(text)
	_mutex.unlock()
	if not known:
		Log.info("integrity", text)


func _scan() -> void:
	if not _library_checked:
		_library_checked = true
		_check_library(BuildIdentity.library_path(), BuildIdentity.library_stamp())
	match OS.get_name():
		"Android":
			_scan_process()
			_scan_android()
		"Linux":
			_scan_process()
			_scan_tools(_linux_processes())
		"Windows":
			_scan_windows()


## Debugger and in-process hooks, from the process's own /proc entries (Android and Linux).
func _scan_process() -> void:
	var tracer := IntegrityProbes.tracer(_proc_text("/proc/self/status", 64))
	if tracer > 0:
		report("debugger attached (tracer pid %d)" % tracer)
	var maps := _proc_text("/proc/self/maps", 20000)
	for marker in IntegrityProbes.hooks(maps):
		report("hooking library loaded (%s)" % marker)
	var names := PackedStringArray()
	for task in DirAccess.get_directories_at("/proc/self/task"):
		names.append(_proc_text("/proc/self/task/%s/comm" % task, 1).strip_edges())
	for marker in IntegrityProbes.threads(names):
		report("instrumentation thread (%s)" % marker)
	if OS.get_name() == "Android" and not _signer_checked:
		_signer_checked = true
		_check_signer(IntegrityProbes.installed_apk(maps))


func _scan_android() -> void:
	var package := str(ProjectSettings.get_setting(PACKAGE_SETTING, ""))
	if IntegrityProbes.foreign_data_dir(OS.get_user_data_dir(), package):
		report("the game runs inside another app (virtual space)")
	for path in IntegrityProbes.ROOT_FILES:
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			_note("rooted device (%s)" % path)
			break
	var model := OS.get_model_name().to_lower()
	for marker in IntegrityProbes.EMULATOR_MODELS:
		if marker in model:
			_note("emulator (%s)" % model)
	for path in IntegrityProbes.EMULATOR_FILES:
		if FileAccess.file_exists(path):
			_note("emulator (%s)" % path)
			break


## The battle runs in the library beside the game: one with other rules in it is found by the
## fingerprint the export wrote into the package. Development builds have none.
func _check_library(path: String, stamp: String) -> void:
	if path.is_empty() or stamp.is_empty() or not FileAccess.file_exists(path):
		return
	if IntegrityProbes.library_digest(FileAccess.get_file_as_bytes(path)) != stamp:
		report("the battle library is not the one of this build (%s)" % path.get_file())


## A repackaged APK carries another signing certificate. Off until the release fingerprints are
## listed in the project setting (docs/ANTICHEAT.md tells where to find them).
func _check_signer(apk: String) -> void:
	var allowed := str(ProjectSettings.get_setting(SIGNERS_SETTING, "")).split(",", false)
	if allowed.is_empty():
		return
	var fingerprint := ApkSignature.fingerprint(apk) if not apk.is_empty() else ""
	if fingerprint.is_empty():
		_note("APK signature unreadable (%s)" % apk.get_file())
	elif not IntegrityProbes.known_signer(fingerprint, allowed):
		report("APK signed with an unknown key (%s…)" % fingerprint.left(16))


func _scan_tools(processes: PackedStringArray) -> void:
	for marker in IntegrityProbes.tools(processes):
		report("cheat tool running (%s)" % marker)


func _scan_windows() -> void:
	if not ClassDB.class_has_method(DIAGNOSTICS, &"environment"):
		return  # a library from before 0.26 (or none): nothing to ask
	var native: Object = ClassDB.instantiate(DIAGNOSTICS)
	var seen: Dictionary = native.call(&"environment")
	var debugger: bool = seen.get("debugger", false)
	if debugger:
		report("debugger attached")
	var modules: PackedStringArray = seen.get("modules", PackedStringArray())
	for marker in IntegrityProbes.hooks("\n".join(modules)):
		report("hooking library loaded (%s)" % marker)
	var beside: PackedStringArray = seen.get("beside", PackedStringArray())
	for file in IntegrityProbes.planted(beside):
		report("unknown library loaded from the game's folder (%s)" % file)
	var processes: PackedStringArray = seen.get("processes", PackedStringArray())
	_scan_tools(processes)


func _linux_processes() -> PackedStringArray:
	var names := PackedStringArray()
	for entry in DirAccess.get_directories_at("/proc"):
		if entry.is_valid_int():
			names.append(_proc_text("/proc/%s/comm" % entry, 1))
	return names


## Reads up to [param max_lines] of a /proc file (their length reads as 0, so line by line).
static func _proc_text(path: String, max_lines: int) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var lines := PackedStringArray()
	while lines.size() < max_lines and not file.eof_reached():
		lines.append(file.get_line())
	return "\n".join(lines)
