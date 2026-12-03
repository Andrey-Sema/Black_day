extends SceneTree
## Dev: input lag of a move order in the real battle scene, from the order to the first frame
## that shows the squad moving (docs/OPTIMIZATION.md, "Задержка ввода").
##   godot --headless --path . -s res://tools/input_latency.gd -- --fps=60 --trials=12
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/input_latency.gd
## Gives each trial a standing player squad a move order (as a click does: BattleSandbox._submit)
## and counts the time and frames until its leader is drawn a pixel and a half further along
## the order. The display (V-Sync, the monitor) adds its own frames on top.

var _sandbox: Node2D
var _fps := 60
var _trials := 12
var _frames := 0
var _trial := 0
var _squad: SimSquad
var _leader_id := -1
var _start_usec := 0
var _start_frame := 0
var _from := Vector2.ZERO
var _heading := Vector2.ZERO
var _waiting := false
var _next_at := 0
var _results: Array[float] = []
var _result_frames: Array[int] = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fps="):
			_fps = arg.trim_prefix("--fps=").to_int()
		elif arg == "--no-native":
			NativeBridge.enabled = false
		elif arg.begins_with("--trials="):
			_trials = arg.trim_prefix("--trials=").to_int()
	Engine.max_fps = _fps
	_sandbox = (load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene).instantiate()
	# The HUD is reached untyped: its scripts use autoloads, which a -s script cannot name.
	_menu().set("allow_quit", false)
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if DisplayServer.get_name() == "headless":
		# No drawing, so no frame_pre_draw: start the due ticks as the scene would.
		_sandbox.call_deferred("_on_frame_pre_draw")
	if _frames == 3:
		_menu().call("choose", &"commander")
		_next_at = _frames + _fps  # let the battle settle for a second
	if _frames < 3 or _frames < _next_at:
		return false
	var runner: SimRunner = _sandbox.get("runner")
	if runner == null or not runner.is_ready():
		return false  # the scene holds this frame too: the world is the job's
	var world: SimWorld = _sandbox.get("world")
	var soldiers: SoldierArt = _sandbox.get("_soldiers")
	if _waiting:
		var leader := world.get_unit(_leader_id)
		if leader == null or not soldiers.drawn.has(_leader_id):
			_waiting = false
			return false
		var moved := (soldiers.drawn[_leader_id] - _from).dot(_heading)
		if moved >= 1.5:
			_results.append((Time.get_ticks_usec() - _start_usec) / 1000.0)
			_result_frames.append(_frames - _start_frame)
			_waiting = false
			_next_at = _frames + _fps / 2
		elif _frames - _start_frame > _fps * 2:
			_waiting = false  # never moved (blocked): not counted
			_next_at = _frames + 1
		return false
	if _results.size() >= _trials:
		_report()
		return true
	_order(world, soldiers)
	return false


func _menu() -> Object:
	var hud: Object = _sandbox.get("_hud")
	return hud.get("menu")


func _order(world: SimWorld, soldiers: SoldierArt) -> void:
	_squad = null
	for squad in world.squads:
		var free := squad.team == 0 and not squad.members.is_empty() and not squad.routed
		free = free and squad.order == SimSquad.Order.NONE and squad.order_queue.is_empty()
		# Standing still: an order to a marching squad measures a turn, not a start.
		free = free and squad.members[0].velocity.length() < 1.0
		if free and squad.mode != SimSquad.Mode.ENGAGE and soldiers.drawn.has(squad.members[0].id):
			_squad = squad
			break
	if _squad == null:
		_next_at = _frames + 5
		return
	var leader := _squad.members[0]
	_leader_id = leader.id
	_from = soldiers.drawn[_leader_id]
	_heading = Vector2.LEFT if _trial % 2 == 0 else Vector2.RIGHT
	_trial += 1
	var point := _squad.anchor + _heading * 60.0
	_start_usec = Time.get_ticks_usec()
	_start_frame = _frames
	_waiting = true
	_sandbox.call(
		"_submit", MoveCommand.create(world.tick + 1, PackedInt32Array([_squad.id]), point)
	)


func _report() -> void:
	var sorted := _results.duplicate()
	sorted.sort()
	var total := 0.0
	for value in _results:
		total += value
	var frames := 0
	for value in _result_frames:
		frames += value
	print(
		(
			(
				"input lag at %d fps, %d orders: mean %.0f ms, median %.0f ms, worst %.0f ms;"
				+ " %.1f frames on average"
			)
			% [
				_fps,
				_results.size(),
				total / _results.size(),
				sorted[sorted.size() / 2],
				sorted[sorted.size() - 1],
				float(frames) / _result_frames.size()
			]
		)
	)
	_sandbox.queue_free()
