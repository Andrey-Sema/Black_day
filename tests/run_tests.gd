extends SceneTree
## Headless test runner. Usage: tools/run_tests.sh [--filter=name]
## Tests run on the first frame, once autoloads are in the tree, so tests may add nodes to
## the tree and `await` frames (see TestCase.frames).

const TEST_ROOT: String = "res://tests"


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.trim_prefix("--filter=")
	var files := _collect(TEST_ROOT)
	files.sort()
	var passed := 0
	var failed := 0
	var started := Time.get_ticks_msec()
	for path in files:
		if filter != "" and not path.contains(filter):
			continue
		var script := load(path) as GDScript
		if script == null:
			printerr("FAIL  %s: cannot load script" % path)
			failed += 1
			continue
		for method in script.get_script_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			var instance := script.new() as TestCase
			instance.tree = self
			instance.before_each()
			await instance.call(name)
			if instance.failures.is_empty():
				passed += 1
				print("ok    %s :: %s" % [path.get_file(), name])
			else:
				failed += 1
				printerr(
					(
						"FAIL  %s :: %s\n    %s"
						% [path.get_file(), name, "\n    ".join(instance.failures)]
					)
				)
	var elapsed := (Time.get_ticks_msec() - started) / 1000.0
	print("\n%d passed, %d failed in %.2fs" % [passed, failed, elapsed])
	quit(1 if failed > 0 else 0)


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
