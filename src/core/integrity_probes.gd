class_name IntegrityProbes
extends RefCounted
## What IntegrityGuard looks at, as pure functions over text the system gives: the process
## status, its memory map, thread names, process lists. Kept apart from the guard so that each
## sign is tested on sample text, without a rooted phone or a debugger.

## Libraries that hook or rewrite a running game when they are loaded into its process.
const HOOK_MARKERS: PackedStringArray = [
	"frida",
	"xposed",
	"lspd",
	"lsposed",
	"edxp",
	"substrate",
	"sandhook",
	"libwhale",
	"libpine",
	"gameguardian",
	"speedhack",
	"vehdebug",
	"allochook",
]
## Threads Frida's agent starts inside the process it instruments.
const THREAD_MARKERS: PackedStringArray = ["gum-js-loop", "frida", "gmain", "linjector"]
## Memory editors and trainers running next to the game (Windows and Linux process names).
const TOOL_MARKERS: PackedStringArray = [
	"cheatengine",
	"cheat engine",
	"artmoney",
	"wemod",
	"scanmem",
	"gameconqueror",
	"pince",
	"x64dbg",
	"x32dbg",
	"ollydbg",
	"ida64",
	"windbg",
	"reclass",
	"squalr",
	"tsearch",
	"plitch",
	"extreme injector",
]
## What may lie beside the game and be loaded from there (Windows): its own library, Steam's
## and the graphics libraries an engine build may bring.
const OWN_MODULES: PackedStringArray = [
	"libblackday.", "~libblackday.", "steam_api", "d3d12", "dxil", "libegl", "libglesv2"
]
## Files that a rooted Android leaves where an app can see them.
const ROOT_FILES: PackedStringArray = [
	"/system/bin/su",
	"/system/xbin/su",
	"/sbin/su",
	"/su/bin/su",
	"/data/local/xbin/su",
	"/data/local/bin/su",
	"/system/app/Superuser.apk",
	"/system/bin/.ext/su",
	"/data/adb/magisk",
]
## Files only Android emulators have.
const EMULATOR_FILES: PackedStringArray = [
	"/dev/qemu_pipe",
	"/dev/socket/qemud",
	"/system/bin/nox-prop",
	"/system/bin/ttVM-prop",
	"/system/lib/libc_malloc_debug_qemu.so",
]
const EMULATOR_MODELS: PackedStringArray = ["sdk_gphone", "emulator", "android sdk built for"]


## The process id that traces (debugs) this process, from /proc/self/status; 0 when none.
static func tracer(status: String) -> int:
	for line in status.split("\n"):
		if line.begins_with("TracerPid:"):
			return line.trim_prefix("TracerPid:").strip_edges().to_int()
	return 0


## Hooking libraries mapped into this process, from /proc/self/maps or a module list.
static func hooks(maps: String) -> PackedStringArray:
	return _matches(maps.to_lower(), HOOK_MARKERS)


## Instrumentation threads among this process's thread names.
static func threads(names: PackedStringArray) -> PackedStringArray:
	return _matches("\n".join(names).to_lower(), THREAD_MARKERS)


## Memory editors and debuggers among running process names.
static func tools(processes: PackedStringArray) -> PackedStringArray:
	return _matches("\n".join(processes).to_lower(), TOOL_MARKERS)


## Libraries loaded from the game's own folder that do not belong to it: a version.dll or a
## dinput8.dll put there is loaded in place of the system's one and brings the cheat with it.
static func planted(beside: PackedStringArray) -> PackedStringArray:
	var found := PackedStringArray()
	for file in beside:
		var name := file.to_lower()
		var own := false
		for start in OWN_MODULES:
			own = own or name.begins_with(start)
		if not own:
			found.append(name)
	return found


## The SHA-256 of a library as it was built: a Windows file is read without its Authenticode
## signature (the checksum, the entry that points to it and the certificate at the end), which
## a release may get after the export. tools/release/release_check.py computes the same.
static func library_digest(bytes: PackedByteArray) -> String:
	var data := bytes
	if data.size() > 0x40 and data[0] == 0x4d and data[1] == 0x5a:
		var header := data.decode_u32(0x3c) + 24
		var wide := header + 152 <= data.size() and data.decode_u16(header) == 0x20b
		if wide:
			var entry := header + 112 + 4 * 8
			var signature := data.decode_u32(entry)
			data = data.duplicate()
			data.encode_u32(header + 64, 0)
			data.encode_u64(entry, 0)
			if signature > 0 and signature < data.size():
				data.resize(signature)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(data)
	return hash.finish().hex_encode()


## True when the game's data folder is not its own: it runs inside another app (a "virtual
## space" or app cloner, where memory editors reach it without root).
static func foreign_data_dir(user_dir: String, package: String) -> bool:
	if package.is_empty() or user_dir.is_empty():
		return false
	return not ("/%s/" % package) in (user_dir + "/")


## The installed APK of this app, from the paths its memory map shows; "" when not found.
static func installed_apk(maps: String) -> String:
	for line in maps.split("\n"):
		var at := line.find("/data/app/")
		if at < 0:
			continue
		var path := line.substr(at).strip_edges()
		var apk := path.find(".apk")
		if apk >= 0:
			return path.left(apk + 4)
		var lib := path.find("/lib/")
		if lib >= 0:
			return path.left(lib) + "/base.apk"
	return ""


## True when [param fingerprint] (hex SHA-256 of the signing certificate) is one of
## [param allowed]; colons, spaces and case do not matter (Play Console shows "AB:CD:...").
static func known_signer(fingerprint: String, allowed: PackedStringArray) -> bool:
	var given := _hex(fingerprint)
	for entry in allowed:
		if not given.is_empty() and _hex(entry) == given:
			return true
	return false


static func _hex(text: String) -> String:
	return text.replace(":", "").replace(" ", "").strip_edges().to_lower()


static func _matches(text: String, markers: PackedStringArray) -> PackedStringArray:
	var found := PackedStringArray()
	for marker in markers:
		if marker in text:
			found.append(marker)
	return found


## Notices a game clock that runs faster or slower than the wall clock: speed hacks (Cheat
## Engine, GameGuardian) scale the timers a game reads but rarely the system time. A single odd
## window is ignored (the wall clock was set, the computer slept): only [const STRIKES] windows
## in a row count.
class SpeedProbe:
	const WINDOW_SEC: float = 20.0
	const TOLERANCE: float = 0.12
	const STRIKES: int = 3

	var strikes: int = 0
	var _mono_start: int = -1
	var _wall_start: float = 0.0

	## Starts over (the app was paused: the game clock stops while the phone sleeps).
	func reset() -> void:
		_mono_start = -1
		strikes = 0

	## Feeds one reading: [param mono_usec] the game's monotonic clock, [param wall_sec] the
	## system time. Returns the clock ratio once the run is suspicious, otherwise 0.
	func sample(mono_usec: int, wall_sec: float) -> float:
		if _mono_start < 0:
			_mono_start = mono_usec
			_wall_start = wall_sec
			return 0.0
		var mono := float(mono_usec - _mono_start) / 1000000.0
		if mono < WINDOW_SEC:
			return 0.0
		var wall := wall_sec - _wall_start
		_mono_start = mono_usec
		_wall_start = wall_sec
		var ratio := mono / wall if wall > 0.001 else 1000.0
		if absf(ratio - 1.0) <= TOLERANCE:
			strikes = 0
			return 0.0
		strikes += 1
		if strikes < STRIKES:
			return 0.0
		strikes = 0
		return ratio
