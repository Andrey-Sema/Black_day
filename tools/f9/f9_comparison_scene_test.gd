extends Node
## Run with a fresh XDG_DATA_HOME and --headless. Exercises the actual F9 key binding.


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var packed := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	var battle := packed.instantiate() as BattleSession
	get_tree().root.add_child(battle)
	battle._story.open = false
	battle._hud.menu.hide()
	battle._review.frame_history = FrameHistory.new()
	var press := InputEventKey.new()
	press.keycode = KEY_F9
	press.physical_keycode = KEY_F9
	press.pressed = true
	Input.parse_input_event(press)
	for unused in 10:
		await get_tree().process_frame
	var dir := BugReport.REPORT_DIR
	if not DirAccess.dir_exists_absolute(dir):
		_fail("physical key did not save a report")
		return
	var reports := DirAccess.get_files_at(dir)
	for name: String in reports:
		if not name.ends_with(".json"):
			continue
		var path := dir.path_join(name)
		var parsed: Variant = DataConvert.parse_json(FileAccess.get_file_as_string(path))
		if not parsed is Dictionary:
			continue
		var performance: Dictionary = (parsed as Dictionary).get("performance", {})
		var compare: Dictionary = performance.get("f9_comparison", {})
		var pane: Dictionary = compare.get("measurement", {})
		var summary := FileAccess.get_file_as_string(path.get_basename() + "_perf.txt")
		if compare.has("version") and pane.has("reason") and not summary.is_empty():
			print("F9 physical key: report, build and insufficient-sample sidecar OK")
			get_tree().quit()
			return
	_fail("the report or sidecar did not include the expected comparison metadata")


func _fail(reason: String) -> void:
	push_error("F9 comparison: " + reason)
	get_tree().quit(1)
