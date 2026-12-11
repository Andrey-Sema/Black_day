extends SceneTree
## Cost of the siege ground shader (StonewatchGround) at full and reduced detail, in the real
## battle scene, with the simulation paused so only drawing is measured. Rounds alternate the
## detail shares (A/B/C, then again) so drift on a shared machine hits all of them alike.
##   xvfb-run -a -s "-screen 0 2400x1080x24" godot --path . --rendering-driver opengl3 \
##       --resolution 2400x1080 -s res://tools/profile_ground.gd -- --shares=1,0.75,0.5
## Options: --frames=N per round (120), --rounds=N (3), --shot=/tmp/ground (writes
## /tmp/ground-<share>.png without the interface, for a picture comparison), --hud (keep the
## interface on while measuring).
## Prints per share: median and p95 frame time, and the GPU/CPU render time the engine
## measured for the window and for the off-screen ground image. On a software renderer
## (llvmpipe) the GPU time is CPU work and only the ratios between shares mean anything.

var _shares := PackedFloat64Array([1.0, 0.75, 0.5])
var _frames_per_round: int = 120
var _rounds: int = 3
var _shot: String = ""
var _hud: bool = false
var _sandbox: Node2D
var _ground: StonewatchGround
var _frame: int = 0
var _plan: Array[float] = []
var _step: int = -1
var _left: int = 0
var _warm: int = 0
var _last_usec: int = 0
var _results: Dictionary[float, Dictionary] = {}
## Pictures for each share without the interface (the measurement runs after).
var _shot_index: int = 0
var _shot_wait: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shares="):
			_shares = arg.trim_prefix("--shares=").split_floats(",")
		elif arg.begins_with("--frames="):
			_frames_per_round = maxi(10, arg.trim_prefix("--frames=").to_int())
		elif arg.begins_with("--rounds="):
			_rounds = maxi(1, arg.trim_prefix("--rounds=").to_int())
		elif arg.begins_with("--shot="):
			_shot = arg.trim_prefix("--shot=")
		elif arg == "--hud":
			_hud = true
	for _round in _rounds:
		for share in _shares:
			_plan.append(share)
	for share in _shares:
		var entry := {}
		for key: String in ["frames", "gpu", "cpu", "port_gpu"]:
			entry[key] = PackedFloat64Array()
		_results[share] = entry
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 30:
		_stage()
	if _frame <= 60:
		return false
	if _shot != "" and _step < 0:
		return _shoot()
	var now := Time.get_ticks_usec()
	if _left > 0:
		if _warm > 0:
			_warm -= 1
		else:
			_record(now)
		_left -= 1
		_last_usec = now
		return false
	_step += 1
	if _step >= _plan.size():
		_report()
		return true
	_ground.set_detail_scale(_plan[_step])
	_warm = 20
	_left = _frames_per_round + _warm
	_last_usec = now
	return false


func _stage() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var runner: SimRunner = _sandbox.get("runner")
	runner.collect()
	(_sandbox.get("_story") as Object).set("open", false)
	(_sandbox.get("_hud") as CanvasLayer).visible = _hud
	(_sandbox.get("ticker") as FixedTicker).paused = true
	_ground = _sandbox.get("_ground")
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


func _shoot() -> bool:
	(_sandbox.get("_hud") as CanvasLayer).visible = false
	if _shot_index >= _shares.size():
		(_sandbox.get("_hud") as CanvasLayer).visible = _hud
		_step = -1
		_shot = ""
		return false
	if _shot_wait == 0:
		_ground.set_detail_scale(_shares[_shot_index])
		_shot_wait = 10
		return false
	_shot_wait -= 1
	if _shot_wait == 0:
		var path := "%s-%s.png" % [_shot, str(_shares[_shot_index])]
		root.get_texture().get_image().save_png(path)
		print("saved ", path)
		_shot_index += 1
	return false


func _record(now: int) -> void:
	var entry: Dictionary = _results[_plan[_step]]
	var rid := root.get_viewport_rid()
	var port: SubViewport = _ground.get("_port")
	var port_gpu := 0.0
	if port != null:
		RenderingServer.viewport_set_measure_render_time(port.get_viewport_rid(), true)
		port_gpu = RenderingServer.viewport_get_measured_render_time_gpu(port.get_viewport_rid())
	# Packed arrays inside a Dictionary are values: append to a copy, then store it back.
	_append(entry, "frames", (now - _last_usec) / 1000.0)
	_append(entry, "gpu", RenderingServer.viewport_get_measured_render_time_gpu(rid))
	_append(entry, "cpu", RenderingServer.viewport_get_measured_render_time_cpu(rid))
	_append(entry, "port_gpu", port_gpu)


static func _append(entry: Dictionary, key: String, value: float) -> void:
	var values: PackedFloat64Array = entry[key]
	values.append(value)
	entry[key] = values


static func _quantile(values: PackedFloat64Array, q: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(roundi(q * (sorted.size() - 1)), 0, sorted.size() - 1)]


func _report() -> void:
	var size := root.size
	var adapter := RenderingServer.get_video_adapter_name()
	print("ground detail, window %dx%d, %s" % [size.x, size.y, adapter])
	print("%d rounds x %d frames" % [_rounds, _frames_per_round])
	print("share | frame p50 ms | frame p95 ms | window GPU p50 ms | ground image GPU p50 ms")
	for share in _shares:
		var entry: Dictionary = _results[share]
		var frames: PackedFloat64Array = entry["frames"]
		var gpu: PackedFloat64Array = entry["gpu"]
		var port_gpu: PackedFloat64Array = entry["port_gpu"]
		var row := "%.2f | %.2f" % [share, _quantile(frames, 0.5)]
		row += " | %.2f" % _quantile(frames, 0.95)
		row += " | %.2f" % _quantile(gpu, 0.5)
		row += " | %.2f" % _quantile(port_gpu, 0.5)
		print(row)
