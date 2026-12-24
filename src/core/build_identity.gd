class_name BuildIdentity
extends RefCounted
## Which sources this game and its native library were built from, as the running build
## itself reports them (docs/release/WINDOWS_RELEASE_CHECK.md).
##
## The release export writes res://data/build_stamp.json (git-ignored) with the full Git SHA
## of the clean checkout; a development build has none and reports "dev". The native
## library carries its own stamp (NativeKernels.build_commit, set by scons
## blackday_commit=<sha>). tools/release/release_check.py compares both with the SHA under
## test, and the versions each native class was built with against what this game expects:
## a library from older sources fails that comparison and the game would run the GDScript
## reference instead.

const STAMP_PATH: String = "res://data/build_stamp.json"
## The key in the stamp file; the release check also finds it in the exported executable.
const STAMP_KEY: String = "blackday_build_commit"
## Fingerprints of the native libraries the package was exported with, by file name.
const LIBRARIES_KEY: String = "blackday_libraries"
const DEV: String = "dev"

static var _native: Dictionary = {}


## The full Git SHA of the export, or "dev" without a valid stamp.
static func commit() -> String:
	return parse_stamp(FileAccess.get_file_as_string(STAMP_PATH))


## The SHA in a stamp file's text, or "dev" when it is missing or malformed.
static func parse_stamp(text: String) -> String:
	if text.is_empty():
		return DEV
	var data: Variant = DataConvert.parse_json(text)
	if not data is Dictionary:
		return DEV
	var sha := str((data as Dictionary).get(STAMP_KEY, ""))
	return sha if is_full_sha(sha) else DEV


## The fingerprint (IntegrityProbes.library_digest) of this platform's library as exported;
## "" in a development build.
static func library_stamp() -> String:
	var text := FileAccess.get_file_as_string(STAMP_PATH)
	if text.is_empty():
		return ""
	var data: Variant = DataConvert.parse_json(text)
	return parse_library_stamp(data, library_path().get_file())


static func parse_library_stamp(data: Variant, file: String) -> String:
	if not data is Dictionary:
		return ""
	var libraries: Variant = (data as Dictionary).get(LIBRARIES_KEY)
	return str((libraries as Dictionary).get(file, "")) if libraries is Dictionary else ""


static func is_full_sha(text: String) -> bool:
	if text.length() != 40:
		return false
	for c in text:
		if not c in "0123456789abcdef":
			return false
	return true


## What the loaded native library is: its file, its stamp and, per class, the version it was
## built with next to the version this game expects (-1: the class or method is missing).
## Computed once: the library cannot change while the game runs.
static func native() -> Dictionary:
	if _native.is_empty():
		_native = _read_native()
	return _native


static func _read_native() -> Dictionary:
	var loaded := ClassDB.class_exists(NativeBridge.CLASS)
	var path := library_path()
	var out := {
		"loaded": loaded,
		"file": path,
		"sha256": FileAccess.get_sha256(path) if FileAccess.file_exists(path) else "",
		"commit": "",
		"versions":
		{
			"NativeKernels": _versions(NativeBridge.CLASS, &"version", NativeBridge.VERSION),
			"NativeTargets": _versions(TargetMirror.CLASS, &"version", TargetMirror.VERSION),
			"NativeBattle": _versions(&"NativeBattle", &"version", TargetMirror.VERSION),
			"NativeSprites":
			_versions(SoldierArtNative.CLASS, &"version", SoldierArtNative.VERSION),
			"NativeSiegeSession":
			_versions(SimRoute.SESSION_CLASS, &"owner_version", SiegeSession.VERSION),
		},
	}
	if loaded:
		var kernels: Object = ClassDB.instantiate(NativeBridge.CLASS)
		if kernels != null:
			if kernels.has_method(&"build_commit"):
				out["commit"] = str(kernels.call(&"build_commit"))
			if not kernels is RefCounted:
				kernels.free()
	return out


## The library file this platform loads (beside the executable in an export).
static func library_path() -> String:
	var platform := ""
	var suffix := ""
	match OS.get_name():
		"Windows":
			platform = "windows"
			suffix = "dll"
		"Linux":
			platform = "linux"
			suffix = "so"
		_:
			return ""
	var target := "template_debug" if OS.is_debug_build() else "template_release"
	var file := "libblackday.%s.%s.x86_64.%s" % [platform, target, suffix]
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join(file)
	return ProjectSettings.globalize_path("res://bin".path_join(file))


static func _versions(type: StringName, method: StringName, expected: int) -> Dictionary:
	var built := -1
	if ClassDB.class_exists(type):
		var kernel: Object = ClassDB.instantiate(type)
		if kernel != null:
			if kernel.has_method(method):
				built = DataConvert.to_int(kernel.call(method))
			if not kernel is RefCounted:
				kernel.free()
	return {"expected": expected, "built": built}
