extends "res://tools/profile_sprite_pan.gd"
## Supplemental same-process diagnostic, headless only.


class GatherMode:
	extends SoldierArtNative
	var gather_every_regroup: bool = false

	func regroup(art: SoldierArt, world: SimWorld, cull: Rect2) -> bool:
		var camera_only := world == art._grouped_world and world.tick == art._gait_tick
		if gather_every_regroup and camera_only:
			_gather(art, world)
		return super.regroup(art, world, cull)


var _base: SoldierArt
var _before: PackedInt64Array = []
var _before_tick: PackedInt64Array = []
var _before_cam: PackedInt64Array = []


func _setup() -> void:
	super._setup()
	assert(_headless)
	while _case < _settings.size():
		_process(0.0)


func _attach_mode(art: SoldierArt, gather_every_regroup: bool) -> void:
	var wrapper := GatherMode.new()
	wrapper._sprites = art._native._sprites
	wrapper.fused = art._native.fused
	wrapper.gather_every_regroup = gather_every_regroup
	art._native = wrapper


func _next_case() -> void:
	if _base != null:
		_base.free()
		_base = null
	_before.clear()
	_before_tick.clear()
	_before_cam.clear()
	super._next_case()
	if _case < _settings.size():
		_base = SoldierArt.new()
		root.add_child(_base)
		_attach_mode(_base, true)
		_attach_mode(_art, false)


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
	var span := Vector2(WINDOW) / ZOOM
	var shown := Rect2(Vector2(x, 0) - span * 0.5, span)
	var new_tick := _frame % FRAMES_PER_TICK == 0
	if new_tick:
		_world.tick += 1
	var cull_changed := _art._grouped_cull != SoldierArt._snapped(shown.grow(104.0))
	var alpha := float(_frame % FRAMES_PER_TICK) / FRAMES_PER_TICK
	var before: int
	var after: int
	# Alternate ordering independently of tick boundaries.
	if (_frame / FRAMES_PER_TICK) % 2 == 0:
		before = _measure(_base, alpha, shown)
		after = _measure(_art, alpha, shown)
	else:
		after = _measure(_art, alpha, shown)
		before = _measure(_base, alpha, shown)
	if _frame >= WARM:
		_cpu.append(after)
		_before.append(before)
		if new_tick:
			_new_tick.append(after)
			_before_tick.append(before)
		elif cull_changed:
			_camera_only.append(after)
			_before_cam.append(before)
	_frame += 1
	return false


func _measure(art: SoldierArt, alpha: float, shown: Rect2) -> int:
	var t := Time.get_ticks_usec()
	art.render(_world, alpha, shown, DELTA)
	return Time.get_ticks_usec() - t


func _report() -> void:
	print(
		(
			"SPRITE_PAIR "
			+ (
				JSON
				. stringify(
					{
						"fighters": _settings[_case].x,
						"camera": _profile_names[_settings[_case].y],
						"all_before": _stats(_before),
						"all_after": _stats(_cpu),
						"camera_before": _stats(_before_cam),
						"camera_after": _stats(_camera_only),
						"tick_before": _stats(_before_tick),
						"tick_after": _stats(_new_tick),
					}
				)
			)
		)
	)
