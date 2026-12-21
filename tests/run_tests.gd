extends SceneTree
## Headless test runner. Usage: tools/run_tests.sh [--filter=name] [--jobs=N] [--quick]
## Tests run on the first frame, once autoloads are in the tree, so tests may add nodes to
## the tree and `await` frames (see TestCase.frames).
##
## Sharding (tools/run_tests.sh runs one process per core): --shard=K/N runs the K-th of N
## shares of the tests. Tests are dealt out by their measured length (tests/durations.json,
## longest first, each to the least loaded share), so the shares end at about the same time.
## --queue=DIR shares the tests of the share among the processes that name the same folder:
## each takes the longest test nobody has taken yet (claimed by creating DIR/<index>, which only
## one process can do), so the processes end together even when durations.json is out of date.
## --durations=PATH writes this run's lengths (tools/run_tests.sh --record merges them).
## --quick skips the tests that took QUICK_LIMIT seconds or more (tests/durations.json): the
## long simulations. For work in progress; the whole suite still runs before a merge.

const TEST_ROOT: String = "res://tests"
const DURATIONS: String = "res://tests/durations.json"
## Length assumed for a test missing from durations.json (seconds).
const UNKNOWN_SECONDS: float = 1.0
## Tests at least this long show their length in the log.
const SHOW_SECONDS: float = 1.0
## --quick skips the tests measured at least this long (seconds).
const QUICK_LIMIT: float = 5.0


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var filter := ""
	var shard := 0
	var shards := 1
	var record := ""
	var queue := ""
	var quick := false
	var require_native := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.trim_prefix("--filter=")
		elif arg.begins_with("--shard="):
			var parts := arg.trim_prefix("--shard=").split("/")
			if parts.size() == 2:
				shard = parts[0].to_int()
				shards = maxi(1, parts[1].to_int())
		elif arg.begins_with("--queue="):
			queue = arg.trim_prefix("--queue=")
		elif arg.begins_with("--durations="):
			record = arg.trim_prefix("--durations=")
		elif arg == "--quick":
			quick = true
		elif arg == "--no-native":
			NativeBridge.enabled = false  # the GDScript reference only (criterion P8)
		elif arg == "--require-native":
			require_native = true
	if require_native:
		var previous := TargetMirror.enabled
		TargetMirror.enabled = true
		var mirror := TargetMirror.create(64.0)
		TargetMirror.enabled = previous
		var bridge := NativeBridge.create()
		if (
			bridge == null
			or not bridge._kernels.has_method(&"set_execution")
			or mirror == null
			or SoldierBatch.create(mirror) == null
			or SoldierArtNative.create() == null
		):
			printerr(
				"FAIL: --require-native needs current NativeKernels, NativeSprites and NativeTargets"
			)
			quit(1)
			return
	var files := _collect(TEST_ROOT)
	files.sort()
	var tests: Array[PackedStringArray] = []  # [path, method]
	var scripts: Dictionary[String, GDScript] = {}
	var passed := 0
	var failed := 0
	for path in files:
		if filter != "" and not path.contains(filter):
			continue
		var script := load(path) as GDScript
		if script == null:
			if shard == 0:
				printerr("FAIL  %s: cannot load script" % path)
				failed += 1
			continue
		scripts[path] = script
		for method in script.get_script_method_list():
			var name: String = method["name"]
			if name.begins_with("test_"):
				tests.append(PackedStringArray([path, name]))
	if quick:
		var known := _durations()
		var short: Array[PackedStringArray] = []
		for test in tests:
			if DataConvert.to_float(known.get(_key(test), UNKNOWN_SECONDS)) < QUICK_LIMIT:
				short.append(test)
		if shard == 0:
			print("--quick: %d long tests skipped" % (tests.size() - short.size()))
		tests = short
	var mine := _deal(tests, shard, shards)
	if not queue.is_empty():
		tests = _longest_first(tests)
	var lengths: Dictionary[String, float] = {}
	var started := Time.get_ticks_msec()
	for index in tests.size():
		var test := tests[index]
		var key := _key(test)
		if not mine.has(key):
			continue
		if not queue.is_empty() and DirAccess.make_dir_absolute(queue.path_join(str(index))) != OK:
			continue  # another process has it
		var instance := scripts[test[0]].new() as TestCase
		instance.tree = self
		var test_started := Time.get_ticks_usec()
		instance.before_each()
		await instance.call(test[1])
		var seconds := (Time.get_ticks_usec() - test_started) / 1000000.0
		lengths[key] = snappedf(seconds, 0.01)
		var note := "  [%.1fs]" % seconds if seconds >= SHOW_SECONDS else ""
		if instance.failures.is_empty():
			passed += 1
			print("ok    %s :: %s%s" % [test[0].get_file(), test[1], note])
		else:
			failed += 1
			printerr(
				(
					"FAIL  %s :: %s%s\n    %s"
					% [test[0].get_file(), test[1], note, "\n    ".join(instance.failures)]
				)
			)
	if not record.is_empty():
		var file := FileAccess.open(record, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(lengths, "\t", true))
	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	print("\n%d passed, %d failed in %.2fs" % [passed, failed, elapsed])
	quit(1 if failed > 0 else 0)


## Keys ("file :: test") of the tests share [param shard] of [param shards] runs.
static func _deal(
	tests: Array[PackedStringArray], shard: int, shards: int
) -> Dictionary[String, bool]:
	var known := _durations()
	var order := _longest_first(tests)
	var loads := PackedFloat64Array()
	loads.resize(shards)
	var mine: Dictionary[String, bool] = {}
	for test: PackedStringArray in order:
		var lightest := 0
		for i in shards:
			if loads[i] < loads[lightest]:
				lightest = i
		loads[lightest] += known.get(_key(test), UNKNOWN_SECONDS)
		if lightest == shard:
			mine[_key(test)] = true
	return mine


## [param tests] by their measured length, longest first (ties by name): the same order in
## every process.
static func _longest_first(tests: Array[PackedStringArray]) -> Array[PackedStringArray]:
	var known := _durations()
	var order: Array[PackedStringArray] = tests.duplicate()
	order.sort_custom(
		func(a: PackedStringArray, b: PackedStringArray) -> bool:
			var weight_a := DataConvert.to_float(known.get(_key(a), UNKNOWN_SECONDS))
			var weight_b := DataConvert.to_float(known.get(_key(b), UNKNOWN_SECONDS))
			return weight_a > weight_b or (weight_a == weight_b and _key(a) < _key(b))
	)
	return order


static func _key(test: PackedStringArray) -> String:
	return "%s :: %s" % [test[0].get_file(), test[1]]


static func _durations() -> Dictionary:
	if not FileAccess.file_exists(DURATIONS):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DURATIONS))
	return parsed if parsed is Dictionary else {}


func _collect(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for sub in dir.get_directories():
		out.append_array(_collect(dir_path.path_join(sub)))
	for file in dir.get_files():
		if file.begins_with("test_") and file.ends_with(".gd") and file != "test_case.gd":
			out.append(dir_path.path_join(file))
	return out
