extends SceneTree
## Compare CPU time per SoldierArt update, and optionally frame times in a real window.
## godot --headless --path . -s res://tools/profile_sprite_pan.gd
## Add -- --units=1200 --path=pan to run only one case.

const WARM: int = 72
const ARMS: Array[StringName] = [&"swordsman", &"pikeman", &"arquebusier", &"gendarme"]
const DELTA: float = 1.0 / 120.0
const FRAMES_PER_TICK: int = 6
const ZOOM: float = 1.25
const WINDOW := Vector2i(1280, 720)

var _world: SimWorld
var _art: SoldierArt
var _camera: BattleCamera
var _settings: Array[Vector2i] = []
var _profile_names: PackedStringArray = ["still", "pan", "flick"]
var _case: int = -1
var _frame: int = 0
var _sample: int = 720
var _last_draw: int = 0
var _headless: bool = false
var _atlas_limit: int = SoldierArt.LIMIT
var _single_atlas: bool = false
var _instance_range := Vector2i(2147483647, 0)
var _cpu := PackedInt64Array()
var _new_tick := PackedInt64Array()
var _camera_only := PackedInt64Array()
var _glide_only := PackedInt64Array()
var _intervals := PackedInt64Array()


func _initialize() -> void:
	_setup.call_deferred()


func _setup() -> void:
	var size_filter := 0
	var profile := ""
	for arg in OS.get_cmdline_user_args():
		if arg == "--single-atlas":
			_single_atlas = true
		elif arg == "--expand-atlas":
			_atlas_limit = SoldierArt.EXPERIMENT_LIMIT
		elif arg.begins_with("--units="):
			size_filter = arg.trim_prefix("--units=").to_int()
		elif arg.begins_with("--path="):
			profile = arg.trim_prefix("--path=")
		elif arg.begins_with("--samples="):
			_sample = maxi(120, arg.trim_prefix("--samples=").to_int())
	var loads: PackedInt32Array = [600, 1200]
	if size_filter >= 2 and size_filter <= SoldierArt.EXPERIMENT_LIMIT and size_filter % 2 == 0:
		loads = PackedInt32Array([size_filter])
	for fighters in loads:
		for path in _profile_names.size():
			if size_filter != 0 and size_filter != fighters:
				continue
			if not profile.is_empty() and profile != _profile_names[path]:
				continue
			_settings.append(Vector2i(fighters, path))
	_headless = DisplayServer.get_name() == "headless"
	if not _headless:
		root.content_scale_size = Vector2i.ZERO
		root.size = WINDOW
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		RenderingServer.frame_post_draw.connect(_after_draw)
	Engine.max_fps = 0
	_next_case()


func _next_case() -> void:
	_case += 1
	if _case >= _settings.size():
		quit()
		return
	if _art != null:
		_art.free()
		_camera.free()
	_frame = 0
	_last_draw = 0
	_cpu.clear()
	_new_tick.clear()
	_camera_only.clear()
	_glide_only.clear()
	_intervals.clear()
	_instance_range = Vector2i(2147483647, 0)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var area := Rect2(-2200, -1600, 4400, 3200)
	_world = SimWorld.new(db, 1, area)
	for side in 2:
		var left := _settings[_case].x / 2
		var idx := 0
		while left > 0:
			var kind := ARMS[0] if _single_atlas else ARMS[idx % ARMS.size()]
			var point := Vector2(
				(1.0 if side == 1 else -1.0) * (120.0 + (idx / 12) * 128.0),
				(idx % 12 - 5.5) * 135.0
			)
			if _single_atlas:
				point = Vector2((idx % 17 - 8) * 34.0, (idx / 17 - 4) * 52.0)
			var squad := _world.spawn_squad(
				kind, side, point, Vector2.LEFT if side == 1 else Vector2.RIGHT, left
			)
			left -= squad.members.size()
			idx += 1
	_camera = BattleCamera.new()
	_camera.field = BattleSpace.PROJECTION * area
	root.add_child(_camera)
	_camera.zoom = Vector2.ONE * ZOOM
	_art = SoldierArt.new(_atlas_limit)
	root.add_child(_art)
	if not _art.is_native() or _world.units.size() != _settings[_case].x:
		push_error("Benchmark requires NativeSprites and the full troop count")
		quit(1)


func _process(_delta: float) -> bool:
	if _world == null or _case >= _settings.size():
		return false
	if _frame >= WARM + _sample:
		_report()
		_next_case()
		return false
	var x := 0.0
	match _settings[_case].y:
		1:
			x = pingpong(_frame * BattleCamera.PAN_SPEED * DELTA / ZOOM, 960.0) - 480.0
		2:
			x = -400.0 if _frame % 2 == 0 else 400.0
	var center := Vector2(x, 0.0)
	_camera.center_on(center)
	var span := Vector2(WINDOW) / ZOOM
	var shown := Rect2(center - span * 0.5, span) if _headless else _camera.visible_area()
	var new_tick := _frame % FRAMES_PER_TICK == 0
	if new_tick:
		_world.tick += 1
	var cull_changed := _art._grouped_cull != SoldierArt._snapped(shown.grow(104.0))
	var start := Time.get_ticks_usec()
	_art.render(_world, float(_frame % FRAMES_PER_TICK) / FRAMES_PER_TICK, shown, DELTA)
	var elapsed := Time.get_ticks_usec() - start
	if _frame >= WARM:
		_cpu.append(elapsed)
		var drawn_instances := 0
		for batch: SoldierArt.Batch in _art._batches.values():
			drawn_instances += batch.node.multimesh.visible_instance_count
		_instance_range.x = mini(_instance_range.x, drawn_instances)
		_instance_range.y = maxi(_instance_range.y, drawn_instances)
		if new_tick:
			_new_tick.append(elapsed)
		elif cull_changed:
			_camera_only.append(elapsed)
		else:
			_glide_only.append(elapsed)
	_frame += 1
	return false


func _after_draw() -> void:
	var now := Time.get_ticks_usec()
	if _frame > WARM + 1:
		_intervals.append(now - _last_draw)
	_last_draw = now


static func _stats(data: PackedInt64Array) -> Dictionary:
	if data.is_empty():
		return {}
	var ordered := data.duplicate()
	ordered.sort()
	var n := ordered.size()
	var sum: int = 0
	for value in ordered:
		sum += value
	return {
		"n": n,
		"mean_us": float(sum) / n,
		"p50_us": ordered[ceili(n * 0.50) - 1],
		"p95_us": ordered[ceili(n * 0.95) - 1],
		"p99_us": ordered[ceili(n * 0.99) - 1],
	}


func _report() -> void:
	print(
		(
			"SPRITE_PAN "
			+ (
				JSON
				. stringify(
					{
						"fighters": _settings[_case].x,
						"camera": _profile_names[_settings[_case].y],
						"display": DisplayServer.get_name(),
						"atlas_limit": _atlas_limit,
						"single_atlas": _single_atlas,
						"drawn_min": _instance_range.x,
						"drawn_max": _instance_range.y,
						"all_cpu": _stats(_cpu),
						"new_tick": _stats(_new_tick),
						"camera_only": _stats(_camera_only),
						"glide": _stats(_glide_only),
						"frame": _stats(_intervals),
					}
				)
			)
		)
	)
