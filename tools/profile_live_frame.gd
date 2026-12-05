extends SceneTree
## Windowed playtest frame capture: launch the regular game; press F8 in the desired scene.
## godot --path . --resolution 1920x1080 -s res://tools/profile_live_frame.gd -- --seconds=30
## Use the same VSync, renderer, camera, scenario and zoom for both builds.

var _seconds: float = 30.0
var _quit_after: bool = false
var _auto: bool = false
var _key: bool = false
var _started_at: int = 0
var _frame_at: int = 0
var _samples := PackedInt64Array()


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Frame capture requires a renderer and a real window")
		quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seconds="):
			_seconds = clampf(arg.trim_prefix("--seconds=").to_float(), 1.0, 180.0)
		elif arg == "--auto":
			_auto = true
		elif arg == "--quit":
			_quit_after = true
	var scene := str(ProjectSettings.get_setting("application/run/main_scene"))
	if change_scene_to_file(scene) != OK:
		push_error("Unable to load the game's main scene")
		quit(1)
		return
	RenderingServer.frame_post_draw.connect(_sample)
	print("Frame capture: press F8 in the scene to sample for %.0f seconds." % _seconds)


func _process(_delta: float) -> bool:
	var down := Input.is_physical_key_pressed(KEY_F8)
	if (down and not _key) or _auto:
		_auto = false
		if _started_at == 0:
			_begin()
	_key = down
	return false


func _begin() -> void:
	_samples.clear()
	_frame_at = 0
	_started_at = Time.get_ticks_usec()
	print(
		(
			"Start: %s, %s, %s, vsync=%d, fps cap=%d"
			% [
				OS.get_name(),
				RenderingServer.get_current_rendering_method(),
				root.size,
				DisplayServer.window_get_vsync_mode(),
				Engine.max_fps
			]
		)
	)


func _sample() -> void:
	if _started_at == 0:
		return
	var now := Time.get_ticks_usec()
	if _frame_at > 0:
		_samples.append(maxi(1, now - _frame_at))
	_frame_at = now
	if now - _started_at >= int(_seconds * 1000000.0) and not _samples.is_empty():
		_report()
		_started_at = 0
		if _quit_after:
			quit.call_deferred()


func _report() -> void:
	_samples.sort()
	var count := _samples.size()
	var worst_count := maxi(1, ceili(float(count) / 100.0))
	var total_usec := 0
	var worst_usec := 0
	for index in count:
		total_usec += _samples[index]
		if index >= count - worst_count:
			worst_usec += _samples[index]
	print(
		(
			"%d frames | average %.1f FPS | 1%% low %.1f FPS | frame p95 %.2f ms | p99 %.2f ms"
			% [
				count,
				1000000.0 * count / total_usec,
				1000000.0 * worst_count / worst_usec,
				_samples[ceili(count * 0.95) - 1] / 1000.0,
				_samples[ceili(count * 0.99) - 1] / 1000.0
			]
		)
	)
