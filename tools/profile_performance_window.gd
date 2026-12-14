extends SceneTree
## Windowed frame pacing under the actual BattleSandbox scene and an exact army fixture.
## godot --rendering-driver opengl3 -s res://tools/profile_performance_window.gd -- --units=1200
## Run in a disposable user data directory. For the 0.1% tail use --frames=1200 or more.

const ARMS: Array[StringName] = [&"swordsman", &"pikeman", &"arquebusier", &"gendarme"]
const AREA := Rect2(-2200, -1600, 4400, 3200)
const RESOLUTIONS: Dictionary[int, Vector2i] = {
	720: Vector2i(1280, 720),
	1080: Vector2i(1920, 1080),
	1440: Vector2i(2560, 1440),
}

var _fighters: int = 600
var _resolution: int = 1080
var _seed: int = 71
var _warmup: int = 90
var _limit: int = 240
var _duration_usec: int = 0
var _elapsed_usec: int = 0
var _zoom: float = 0.4
var _effects: bool = true
var _simulation: bool = true
var _dense: bool = false
var _pan: bool = false

var _battle: Node2D
var _art: SoldierArt
var _camera: BattleCamera
var _world: SimWorld
var _runner: SimRunner
var _last_draw: int = 0
var _warm_left: int = 0
var _start_tick: int = 0
var _end_tick: int = 0
var _start_held: int = 0
var _tick_job_stamp: int = 0
var _ending: bool = false
var _software: bool = false
var _frames := PackedInt64Array()
var _draw_calls := PackedInt64Array()
var _render_cpu := PackedFloat64Array()
var _render_gpu := PackedFloat64Array()
var _last_jobs := PackedFloat64Array()
var _batched := PackedInt64Array()


func _initialize() -> void:
	_setup.call_deferred()


func _options() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			_fighters = arg.trim_prefix("--units=").to_int()
		elif arg.begins_with("--resolution="):
			_resolution = arg.trim_prefix("--resolution=").to_int()
		elif arg.begins_with("--seed="):
			_seed = arg.trim_prefix("--seed=").to_int()
		elif arg.begins_with("--warmup="):
			_warmup = maxi(1, arg.trim_prefix("--warmup=").to_int())
		elif arg.begins_with("--seconds="):
			_duration_usec = clampi(arg.trim_prefix("--seconds=").to_int(), 1, 60) * 1_000_000
		elif arg.begins_with("--frames="):
			_limit = maxi(10, arg.trim_prefix("--frames=").to_int())
		elif arg.begins_with("--zoom="):
			_zoom = clampf(arg.trim_prefix("--zoom=").to_float(), 0.4, 3.0)
		elif arg == "--effects-hidden":
			_effects = false
		elif arg == "--paused-sim":
			_simulation = false
		elif arg == "--dense":
			_dense = true
		elif arg == "--pan":
			_pan = true
		elif arg != "--help":
			push_error("Unknown window profiler option: %s" % arg)
			return false
	if not RESOLUTIONS.has(_resolution) or _fighters < 0 or _fighters > 2400:
		push_error("Choose 720/1080/1440p and 0–2400 fighters")
		return false
	return true


func _setup() -> void:
	if "--help" in OS.get_cmdline_user_args():
		print("--units=N --resolution=720|1080|1440 --seed=N --warmup=N --frames=N --zoom=F")
		print("--dense --pan --effects-hidden --paused-sim --seconds=1..60 (overrides --frames)")
		quit()
		return
	if DisplayServer.get_name() == "headless" or not _options():
		push_error("The frame profiler requires a drawing window and valid options.")
		quit(2)
		return
	_battle = (load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene).instantiate()
	root.add_child(_battle)
	var hud: Object = _battle.get("_hud")
	var menu: Control = hud.get("menu")
	menu.hide()
	var story: Object = _battle.get("_story")
	story.set("open", false)
	var db: GameDB = _battle.get("db")
	_world = _create_world(db)
	if _world.units.size() != _fighters:
		push_error("Incomplete benchmark fixture")
		quit(2)
		return
	# CLI scripts compile before autoloads. Load the save class only after Log exists.
	var save_script := load("res://src/core/battle_save.gd") as GDScript
	var checkpoint: RefCounted = save_script.new()
	checkpoint.set("replay", BattleSetup.sandbox_replay(_seed, false))
	_battle.set("_resume", checkpoint)
	_battle.set("_restored_world", _world)
	_battle.set("scenario", 3)
	_battle.call("_open_scenario")
	# The synthetic formation cannot be replayed by the regular sandbox witness.
	# Do not start an unrelated background replay, even for the zero-troop draw.
	var review: Object = _battle.get("_review")
	if review != null:
		review.set("logged", true)
	_camera = _battle.get("_camera")
	_art = _battle.get("_soldiers")
	_runner = _battle.get("runner")
	var effect_layer: Node2D = _battle.get("_feedback")
	effect_layer.visible = _effects
	var ticker: FixedTicker = _battle.get("ticker")
	ticker.paused = not _simulation or _fighters == 0
	_camera.zoom = Vector2.ONE * _zoom
	_camera.center_on(Vector2.ZERO)
	root.size = RESOLUTIONS[_resolution]
	Input.warp_mouse(Vector2(root.size) * 0.5)
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var adapter := RenderingServer.get_video_adapter_name().to_lower()
	_software = (
		"llvmpipe" in adapter
		or "softpipe" in adapter
		or "swiftshader" in adapter
		or "software" in adapter
	)
	_warm_left = _warmup
	RenderingServer.frame_post_draw.connect(_record)


func _create_world(db: GameDB) -> SimWorld:
	var world := SimWorld.new(db, _seed, AREA)
	for team in 2:
		var soldiers := (_fighters + 1) / 2 if team == 0 else _fighters / 2
		var squad_index := 0
		var side := -1.0 if team == 0 else 1.0
		var rows := 16
		var interval := Vector2(128, 130)
		var near := 200.0
		if _dense:
			interval = Vector2(50, 47)
			near = 55.0
		while soldiers > 0:
			var kind := ARMS[squad_index % ARMS.size()]
			var at := Vector2(
				side * (near + (squad_index / rows) * interval.x),
				(squad_index % rows - (rows - 1) * 0.5) * interval.y
			)
			var squad := world.spawn_squad(kind, team, at, Vector2(-side, 0.0), soldiers)
			soldiers -= squad.members.size()
			squad_index += 1
		world.set_team_advance(team, -side)
	return world


func _process(_delta: float) -> bool:
	if _pan and _camera != null and not _ending:
		# Frame-index trajectory, independent of the speed of the benchmark machine.
		var frame := _warmup - _warm_left + _frames.size()
		_camera.center_on(Vector2(pingpong(frame * 6.0, 960.0) - 480.0, 0.0))
	return false


func _record() -> void:
	if _ending:
		return
	var now := Time.get_ticks_usec()
	if _warm_left > 0:
		_end_tick = _world_tick()
		_warm_left -= 1
		_last_draw = now
		return
	if _frames.is_empty():
		_start_held = _runner.held_frames
		_start_tick = _world_tick()
		_tick_job_stamp = _start_tick
		_last_draw = now
		_frames.append(0)  # Anchor only; omitted from reported statistics.
		return
	_elapsed_usec += now - _last_draw
	_frames.append(maxi(1, now - _last_draw))
	_last_draw = now
	var rid := root.get_viewport_rid()
	_draw_calls.append(
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	)
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(rid)
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	if cpu > 0.0:
		_render_cpu.append(cpu)
	if gpu > 0.0 and not _software:
		_render_gpu.append(gpu)
	_batched.append(_art.drawn.size())
	if _runner.is_ready():
		_end_tick = _world.tick
		if _end_tick > _tick_job_stamp and _runner.last_tick_count > 0:
			_tick_job_stamp = _end_tick
			_last_jobs.append(_runner.last_job_usec / (1000.0 * _runner.last_tick_count))
	var done := _elapsed_usec >= _duration_usec if _duration_usec > 0 else _frames.size() > _limit
	if done:
		_ending = true
		_report.call_deferred()


func _world_tick() -> int:
	# The main thread may observe a ready job without joining it, but may not read a busy one.
	return _world.tick if _runner.is_ready() else _end_tick


static func _p(sorted: PackedFloat64Array, ratio: float) -> float:
	return sorted[clampi(ceili(sorted.size() * ratio) - 1, 0, sorted.size() - 1)]


static func _stats(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var total := 0.0
	for value in sorted:
		total += value
	return {
		"n": sorted.size(),
		"mean": total / sorted.size(),
		"p50": _p(sorted, 0.50),
		"p95": _p(sorted, 0.95),
		"p99": _p(sorted, 0.99),
	}


static func _counts_stats(samples: PackedInt64Array) -> Dictionary:
	var converted := PackedFloat64Array()
	for value in samples:
		converted.append(float(value))
	return _stats(converted)


static func _low_fps(sorted_ms: PackedFloat64Array, fraction: float) -> float:
	var n := maxi(1, ceili(sorted_ms.size() * fraction))
	var tail_ms := 0.0
	for i in range(sorted_ms.size() - n, sorted_ms.size()):
		tail_ms += sorted_ms[i]
	return 1000.0 * n / tail_ms


func _report() -> void:
	var ms := PackedFloat64Array()
	for usec in _frames.slice(1):
		ms.append(usec / 1000.0)
	ms.sort()
	var stats := _stats(ms)
	var mean_ms := DataConvert.to_float(stats["mean"])
	var read_tick := _world_tick()
	var completed := maxi(0, read_tick - _start_tick)
	var data := {
		"fixture": "dense" if _dense else "distributed",
		"requested_units": _fighters,
		"seed": _seed,
		"screen": [root.size.x, root.size.y],
		"zoom": _zoom,
		"pan": _pan,
		"effects_layer_visible": _effects,
		"sim_running": _simulation and _fighters > 0,
		"engine": Engine.get_version_info(),
		"debug": OS.is_debug_build(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"software_renderer": _software,
		"rendering_method": RenderingServer.get_current_rendering_method(),
		"display": DisplayServer.get_name(),
		"vsync": DisplayServer.window_get_vsync_mode(),
		"warmup_frames": _warmup,
		"elapsed_us": _elapsed_usec,
		"requested_duration_us": _duration_usec,
		"frame_ms": stats,
		"fps_mean": 1000.0 / mean_ms,
		"fps_median": 1000.0 / _p(ms, 0.5),
		"fps_1pct_low": _low_fps(ms, 0.01),
		"fps_point1pct_low": _low_fps(ms, 0.001) if ms.size() >= 1000 else null,
		"root_viewport_render_cpu_ms": _stats(_render_cpu),
		"root_viewport_render_gpu_ms": _stats(_render_gpu),
		"draw_calls_total": _counts_stats(_draw_calls),
		"batched_sprites": _counts_stats(_batched),
		"render_vram_bytes":
		(
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)
			if not _software
			else null
		),
		"godot_static_memory_bytes": OS.get_static_memory_usage(),
		"held_frames": _runner.held_frames - _start_held,
		"completed_ticks_observed": completed,
		"tick_hz_observed": 1000.0 * completed / (mean_ms * ms.size()),
		"sampled_background_job_per_tick_ms": _stats(_last_jobs),
		"final_units": _world.units.size() if _runner.is_ready() else null,
	}
	print("PERF_WINDOW " + JSON.stringify(data))
	_battle.queue_free()
	quit()
