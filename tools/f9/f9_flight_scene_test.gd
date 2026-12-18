extends Node

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"


func _ready() -> void:
	Engine.max_fps = 60
	call_deferred("_run")


func _run() -> void:
	var scene := (load(SCENE) as PackedScene).instantiate()
	get_tree().root.add_child(scene)
	var battle: BattleSession = scene as BattleSession
	battle._story.open = false
	battle._hud.menu.hide()
	# Exercise the production key path with a graphics-free recorder; intentionally
	# leave RenderingServer's signals disconnected on the headless display.
	battle._review.frame_history = FrameHistory.new()
	battle._review.frame_history.flight = FrameHistory.Flight.new()
	var input := InputEventKey.new()
	input.keycode = KEY_F9
	input.physical_keycode = KEY_F9
	input.pressed = true
	Input.parse_input_event(input)
	for _frame in 10:
		await get_tree().process_frame
	var flight := battle._review.frame_history.flight
	if flight.trigger_us < 0:
		push_error("F9 did not arm the flight recorder")
		get_tree().quit(1)
		return
	var seed := battle.replay.rng_seed
	var tick: int = battle._manual_report["tick"]
	var directory := PackedStringArray()
	if DirAccess.dir_exists_absolute(BugReport.REPORT_DIR):
		directory = DirAccess.get_files_at(BugReport.REPORT_DIR)
	if not directory.is_empty():
		push_error("F9 saved before its post-roll finished")
		get_tree().quit(2)
		return
	await get_tree().create_timer(15.05).timeout
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if DirAccess.dir_exists_absolute(BugReport.REPORT_DIR):
			directory = DirAccess.get_files_at(BugReport.REPORT_DIR)
			if not directory.is_empty():
				break
		await get_tree().process_frame
	if directory.size() != 1:
		push_error("F9 did not produce exactly one report")
		get_tree().quit(3)
		return
	var report: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(BugReport.REPORT_DIR.path_join(directory[0]))
	)
	var captured: Dictionary = report["performance"]["f9_flight"]
	if (
		not (captured["post_complete"] as bool)
		or (captured["actual_after_us"] as float) != float(FrameHistory.Flight.AFTER)
		or report["tick"] != tick
		or not str(directory[0]).contains("seed%d" % seed)
		or (captured["gpu_timing_frames"] as float) != 0.0
		or (captured["frame_count"] as float) < 2.0
		or (captured["event_count"] as float) < 1.0
	):
		push_error("invalid F9 timeline or replay snapshot")
		get_tree().quit(4)
		return
	print("F9 physical key, deferred save, 15 seconds, unavailable GPU and original replay OK")
	get_tree().quit()
