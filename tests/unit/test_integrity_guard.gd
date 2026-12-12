extends TestCase
## Cheat tool detection (IntegrityGuard, IntegrityProbes, ApkSignature) on sample text and a
## hand-built APK, and the masked Seal key: no rooted phone or debugger needed.

const APK_PATH: String = "user://integrity-test.apk"
const CERT_TEXT: String = "a stand-in DER certificate"


func _u32(value: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, value)
	return bytes


func _u64(value: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(8)
	bytes.encode_u64(0, value)
	return bytes


func _prefixed(bytes: PackedByteArray) -> PackedByteArray:
	return _u32(bytes.size()) + bytes


## A v2/v3 scheme value: signers > signer > (signed data > (digests, certificates), ...).
func _scheme(certificate: PackedByteArray) -> PackedByteArray:
	var certificates := _prefixed(_prefixed(certificate))
	var signed := _prefixed(PackedByteArray()) + certificates + _prefixed(PackedByteArray())
	var signer := _prefixed(signed) + _prefixed(PackedByteArray()) + _prefixed(PackedByteArray())
	return _prefixed(_prefixed(signer))


func _pair(id: int, value: PackedByteArray) -> PackedByteArray:
	return _u64(value.size() + 4) + _u32(id) + value


## Local files, the APK Signing Block, a central directory and its end record.
func _write_apk(pairs: PackedByteArray, magic: String = ApkSignature.BLOCK_MAGIC) -> void:
	var entries := "PK\u0003\u0004 local file entries".to_ascii_buffer()
	var block_size := pairs.size() + 24
	var block := _u64(block_size) + pairs + _u64(block_size) + magic.to_ascii_buffer()
	var directory := "PK\u0001\u0002 central directory".to_ascii_buffer()
	var directory_at := entries.size() + block.size()
	var eocd := _u32(ApkSignature.EOCD_MAGIC) + PackedByteArray([0, 0, 0, 0, 1, 0, 1, 0])
	eocd += _u32(directory.size()) + _u32(directory_at) + PackedByteArray([0, 0])
	var file := FileAccess.open(APK_PATH, FileAccess.WRITE)
	file.store_buffer(entries + block + directory + eocd)
	file.close()


func _sha256(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode()


func test_apk_fingerprint_reads_the_signing_certificate() -> void:
	var certificate := CERT_TEXT.to_utf8_buffer()
	_write_apk(_pair(ApkSignature.V2_ID, _scheme(certificate)))
	assert_eq(ApkSignature.fingerprint(APK_PATH), _sha256(certificate))


func test_apk_fingerprint_prefers_v3() -> void:
	var older := "v2 certificate".to_utf8_buffer()
	var newer := "v3 certificate".to_utf8_buffer()
	_write_apk(
		_pair(ApkSignature.V2_ID, _scheme(older)) + _pair(ApkSignature.V3_ID, _scheme(newer))
	)
	assert_eq(ApkSignature.fingerprint(APK_PATH), _sha256(newer))


func test_apk_without_signing_block_has_no_fingerprint() -> void:
	_write_apk(_pair(ApkSignature.V2_ID, _scheme(CERT_TEXT.to_utf8_buffer())), "not a block 1234")
	assert_eq(ApkSignature.fingerprint(APK_PATH), "")
	assert_eq(ApkSignature.fingerprint("user://no-such.apk"), "")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(APK_PATH))


func test_debugger_hooks_and_threads_are_found() -> void:
	assert_eq(IntegrityProbes.tracer("Name:\tgame\nTracerPid:\t4242\nUid:\t1"), 4242)
	assert_eq(IntegrityProbes.tracer("Name:\tgame\nTracerPid:\t0\n"), 0)
	var maps := (
		"7f00-7f10 r-xp 00000000 fd:01 1 /data/app/com.blackday.siege/lib/arm64/libgodot.so\n"
		+ "7f20-7f30 r-xp 00000000 fd:01 2 /data/local/tmp/re.frida.server/frida-agent-64.so\n"
	)
	assert_eq(IntegrityProbes.hooks(maps), PackedStringArray(["frida"]))
	assert_empty(IntegrityProbes.hooks("7f00-7f10 r-xp /system/lib64/libc.so"))
	assert_eq(
		IntegrityProbes.threads(PackedStringArray(["Godot Main", "gum-js-loop"])),
		PackedStringArray(["gum-js-loop"])
	)
	assert_eq(
		IntegrityProbes.tools(PackedStringArray(["explorer.exe", "cheatengine-x86_64.exe"])),
		PackedStringArray(["cheatengine"])
	)
	assert_empty(IntegrityProbes.tools(PackedStringArray(["steam.exe", "discord.exe"])))


func test_virtual_space_and_installed_apk() -> void:
	var package := "com.blackday.siege"
	assert_false(IntegrityProbes.foreign_data_dir("/data/user/0/com.blackday.siege/files", package))
	assert_false(IntegrityProbes.foreign_data_dir("/data/user/10/com.blackday.siege", package))
	assert_true(
		IntegrityProbes.foreign_data_dir(
			"/data/user/0/com.lbe.parallel/parallel/0/com.blackday.siege.x/files", package
		)
	)
	assert_eq(
		IntegrityProbes.installed_apk("7f00 r--p 0 fd:01 9 /data/app/~~a1/com.x-b2/base.apk\n"),
		"/data/app/~~a1/com.x-b2/base.apk"
	)
	var library := "7f00 r-xp 0 fd:01 9 /data/app/com.x-1/lib/arm64/libgodot.so"
	assert_eq(IntegrityProbes.installed_apk(library), "/data/app/com.x-1/base.apk")
	assert_eq(IntegrityProbes.installed_apk("7f00 r-xp /system/lib64/libc.so"), "")


func test_signer_fingerprints_match_in_any_notation() -> void:
	var allowed := PackedStringArray(["AB:CD:EF:01", " 99ff "])
	assert_true(IntegrityProbes.known_signer("abcdef01", allowed))
	assert_true(IntegrityProbes.known_signer("99:FF", allowed))
	assert_false(IntegrityProbes.known_signer("abcdef02", allowed))
	assert_false(IntegrityProbes.known_signer("", allowed))


func test_speed_probe_needs_several_odd_windows() -> void:
	var probe := IntegrityProbes.SpeedProbe.new()
	var second := 1000000
	assert_eq(probe.sample(0, 1000.0), 0.0)
	assert_eq(probe.sample(20 * second, 1020.0), 0.0, "honest clock")
	assert_eq(probe.sample(40 * second, 1060.0), 0.0, "one odd window: the clock was set")
	assert_eq(probe.sample(60 * second, 1080.0), 0.0, "back to normal")
	assert_eq(probe.strikes, 0)
	var wall := 1080.0
	var ratio := 0.0
	for window in 3:
		wall += 10.0  # the game clock runs twice as fast as the system clock
		ratio = probe.sample((80 + 20 * window) * second, wall)
	assert_near(ratio, 2.0, 0.01)
	probe.reset()
	assert_eq(probe.sample(500 * second, 2000.0), 0.0, "starts over after a pause")


func test_guard_reports_each_finding_once() -> void:
	var guard := IntegrityGuard.new()
	assert_true(guard.is_clean())
	guard.report("test finding")
	guard.report("test finding")
	assert_false(guard.is_clean())
	assert_eq(guard.findings.size(), 1)
	guard.free()
	assert_false(Integrity.watching, "tests run headless: the real guard stays idle")
	assert_true(Integrity.is_clean())


func test_seal_key_is_unchanged() -> void:
	# The HMAC of "probe" under the key of 0.25: older signed files must stay valid.
	assert_eq(
		Seal.signature_of("probe"),
		"1a4810c118497559f19bf95123010ca7a3282f2d85e4c4a3d2bf9ca76cb7f744"
	)
