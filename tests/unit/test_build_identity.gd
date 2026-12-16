extends TestCase
## Which sources the running build and its native library come from (BuildIdentity): the
## stamp file, the "dev" fallback and the per-class versions the release check compares.

const SHA: String = "0123456789abcdef0123456789abcdef01234567"


func test_a_stamp_names_a_full_commit_or_the_build_is_dev() -> void:
	var stamp := JSON.stringify({BuildIdentity.STAMP_KEY: SHA})
	assert_eq(BuildIdentity.parse_stamp(stamp), SHA)
	assert_eq(BuildIdentity.parse_stamp(""), BuildIdentity.DEV, "no stamp")
	assert_eq(BuildIdentity.parse_stamp("[1]"), BuildIdentity.DEV, "not an object")
	assert_eq(BuildIdentity.parse_stamp("{"), BuildIdentity.DEV, "broken JSON")
	var short := JSON.stringify({BuildIdentity.STAMP_KEY: SHA.substr(0, 12)})
	assert_eq(BuildIdentity.parse_stamp(short), BuildIdentity.DEV, "an abbreviated SHA")
	var upper := JSON.stringify({BuildIdentity.STAMP_KEY: SHA.to_upper()})
	assert_eq(BuildIdentity.parse_stamp(upper), BuildIdentity.DEV, "git prints lower case")
	assert_false(BuildIdentity.is_full_sha("g".repeat(40)), "not hex")


func test_the_source_tree_has_no_stamp() -> void:
	# Only tools/release/build_checked_windows.sh writes one, for a single export.
	assert_false(FileAccess.file_exists(BuildIdentity.STAMP_PATH), "git-ignored, never kept")
	assert_eq(BuildIdentity.commit(), BuildIdentity.DEV)


func test_the_native_library_reports_its_versions() -> void:
	var info := BuildIdentity.native()
	assert_eq(info.get("loaded"), NativeBridge.available())
	for key: String in ["file", "sha256", "commit", "versions"]:
		assert_true(info.has(key), key)
	var versions: Dictionary = info.get("versions", {})
	var expected := {
		"NativeKernels": NativeBridge.VERSION,
		"NativeTargets": TargetMirror.VERSION,
		"NativeBattle": TargetMirror.VERSION,
		"NativeSprites": SoldierArtNative.VERSION,
		"NativeSiegeSession": SiegeSession.VERSION,
	}
	for name: String in expected:
		var one: Dictionary = versions.get(name, {})
		assert_eq(one.get("expected"), expected[name], name)
		if not NativeBridge.available():
			assert_eq(one.get("built"), -1, "%s without a library" % name)
	if NativeBridge.available():
		var file := str(info.get("file"))
		assert_true(file.get_file().begins_with("libblackday."), file)
		assert_eq(str(info.get("sha256")).length(), 64, "the loaded file's hash")
		# A development library has an empty stamp; a release one a full SHA.
		var stamp := str(info.get("commit"))
		assert_true(stamp.is_empty() or BuildIdentity.is_full_sha(stamp), stamp)
