extends SceneTree
## A/B of just the battlefield marker layer on the same snapshot and drawing window.
## godot --rendering-driver opengl3 -s res://tools/profile_mobile_marks.gd -- --units=600
## This is not a whole-game FPS benchmark. Run with a clean user directory.

const VIEW := Rect2(-620, -310, 1240, 620)

var _fighters := 600
var _seconds := 10.0
var _repeat := 3
var _wounded_step := 10
var _world: SimWorld
var _layer: TimedFeedback
var _options := [false, true]
var _captures := PackedInt64Array()


class TimedFeedback:
	extends BattleFeedback
	var times := PackedInt64Array()
	var sample := false

	func _paint_moving() -> void:
		var start := Time.get_ticks_usec()
		super._paint_moving()
		if sample:
			times.append(Time.get_ticks_usec() - start)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Marker profiler needs a window")
		quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			_fighters = arg.trim_prefix("--units=").to_int()
		elif arg.begins_with("--seconds="):
			_seconds = maxf(0.1, arg.trim_prefix("--seconds=").to_float())
		elif arg.begins_with("--repeat="):
			_repeat = maxi(1, arg.trim_prefix("--repeat=").to_int())
		elif arg.begins_with("--wounded-step="):
			_wounded_step = maxi(1, arg.trim_prefix("--wounded-step=").to_int())
	Engine.max_fps = 60
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(1280, 720)
	_world = _fixture()
	_layer = TimedFeedback.new()
	_layer.position = Vector2(640, 360)
	_layer.soldiers = SoldierArt.new()
	_layer.add_child(_layer.soldiers)
	var first := _world.units[0]
	_layer.soldiers.drawn[first.id] = BattleSpace.project(first.pos) + Vector2(4.0, 1.0)
	root.add_child(_layer)
	_layer._world = _world
	_layer._shown = VIEW
	_layer._selection = Selection.new(0)
	_layer._alpha = 0.5
	for selected: bool in [false, true]:
		var ids := PackedInt32Array([_world.squads[1].id]) if selected else PackedInt32Array()
		_layer._selection.select_ids(ids)
		var reference := await _capture_pixels(false)
		var candidate := await _capture_pixels(true)
		if reference != candidate:
			push_error("Pixel mismatch: %s vs %s (selected=%s)" % [reference, candidate, selected])
			quit(1)
			return
		print("MARK_PIXELS ", _fighters, " selected=", selected, " ", reference)
	_layer._selection.select_ids(PackedInt32Array())
	for run in _repeat:
		for indexed: bool in _options:
			await _measure(indexed, run)
		_options.reverse()
	quit()


func _fixture() -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := SimWorld.new(db, 71, Rect2(-1000, -1000, 2000, 2000))
	for team in 2:
		var sign_x := -1.0 if team == 0 else 1.0
		var side := Vector2(-sign_x, 0.0)
		world.spawn_squad(&"captain", team, Vector2(sign_x * 16.0, 5.0), side, 1)
		var remaining := (_fighters + 1 - team) / 2 - 1
		var group := 0
		while remaining > 0:
			var kind := &"swordsman" if group % 2 == 0 else &"gendarme"
			var at := Vector2(sign_x * (40 + (group % 10) * 47), (group / 10 - 4) * 56)
			var squad := world.spawn_squad(kind, team, at, side, remaining)
			remaining -= squad.members.size()
			group += 1
	for i in world.units.size():
		if i % _wounded_step == 0:
			world.units[i].hp /= 2
		world.units[i].prev_pos = world.units[i].pos - Vector2(5.0, 2.0)
	assert(world.units.size() == _fighters)
	return world


func _capture_pixels(indexed: bool) -> String:
	_layer._snapshot.capture(_world, VIEW.grow(160), indexed)
	_layer._moving.queue_redraw()
	await RenderingServer.frame_post_draw
	# Read back the completed pixels before starting the next test frame.
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(root.get_texture().get_image().get_data())
	return hash.finish().hex_encode()


func _measure(indexed: bool, run: int) -> void:
	_layer._snapshot.capture(_world, VIEW.grow(160), indexed)
	_layer.times.clear()
	_captures.clear()
	for i in 30:
		_layer._moving.queue_redraw()
		await RenderingServer.frame_post_draw
	var start := Time.get_ticks_usec()
	var until := start + int(_seconds * 1000000.0)
	var frame := 0
	_layer.sample = true
	while Time.get_ticks_usec() < until:
		if frame % 3 == 0:  # 20 Hz snapshot with a 60 Hz render target.
			var t := Time.get_ticks_usec()
			_layer._snapshot.capture(_world, VIEW.grow(160), indexed)
			_captures.append(Time.get_ticks_usec() - t)
		_layer._moving.queue_redraw()
		await RenderingServer.frame_post_draw
		frame += 1
	_layer.sample = false
	var output := {
		"fighters": _fighters,
		"wounded_step": _wounded_step,
		"indexed": indexed,
		"repeat": run,
		"frames": frame,
		"seconds": float(Time.get_ticks_usec() - start) / 1000000.0,
		"draw_us": _stats(_layer.times),
		"capture_us": _stats(_captures),
		"cpu_us_per_60hz_frame": _mean(_layer.times) + _mean(_captures) / 3.0,
	}
	print("MARK_CPU ", JSON.stringify(output))


static func _stats(times: PackedInt64Array) -> Dictionary:
	var order := times.duplicate()
	order.sort()
	return {
		"mean": _mean(times),
		"p50": order[ceili(order.size() * 0.5) - 1],
		"p95": order[ceili(order.size() * 0.95) - 1],
	}


static func _mean(times: PackedInt64Array) -> float:
	var total := 0.0
	for usec in times:
		total += usec
	return total / maxi(1, times.size())
