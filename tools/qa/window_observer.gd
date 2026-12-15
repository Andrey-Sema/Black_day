extends SceneTree
## Diagnostic only; no manual draw, worker submission, or profile changes here.
## Caller must give the normal game an isolated user directory.

const BATTLE := "res://scenes/sandbox/battle_sandbox.tscn"
var scene: Node
var pre := 0
var post := 0
var loops := 0
var started := 0
var output: FileAccess


func _initialize() -> void:
	started = Time.get_ticks_msec()
	var path := OS.get_environment("BLACKDAY_WINDOW_PROBE_LOG")
	if not path.is_empty():
		output = FileAccess.open(path, FileAccess.WRITE)
	_mark("PROBE_BEGIN debug=%s display=%s" % [OS.is_debug_build(), DisplayServer.get_name()])
	RenderingServer.frame_pre_draw.connect(_before)
	RenderingServer.frame_post_draw.connect(_after)
	_open.call_deferred()


func _open() -> void:
	_mark("SCENE_LOAD_BEGIN")
	var packed := load(BATTLE) as PackedScene
	if packed == null:
		_mark("SCENE_LOAD_FAILED")
		quit(2)
		return
	scene = packed.instantiate()
	_mark("SCENE_INSTANTIATED")
	root.add_child(scene)
	_mark("SCENE_READY")


func _before() -> void:
	pre += 1
	if pre <= 8:
		_mark("PRE_DRAW %d" % pre)


func _after() -> void:
	post += 1
	if post <= 8:
		_mark("POST_DRAW %d" % post)


func _process(_delta: float) -> bool:
	loops += 1
	if loops == 1 or loops % 30 == 0:
		_sample()
	if Time.get_ticks_msec() - started >= 15000:
		_sample()
		_mark("PROBE_END")
		return true
	return false


func _sample() -> void:
	var runner: Object = scene.get("runner") if is_instance_valid(scene) else null
	var ready: bool = runner.call(&"is_ready") as bool if runner != null else false
	var numbers := "runner=none"
	if runner != null:
		numbers = "runner=busy"
		if ready:
			var w: Object = runner.get("world")
			numbers = (
				"tick=%d cpp=%d jobs=%d backlog=%d"
				% [w.get("tick"), w.get("cpp_ticks"), runner.get("jobs"), runner.call(&"backlog")]
			)
	var bench: Object = scene.get("_bench") if is_instance_valid(scene) else null
	_mark(
		(
			"FRAME process=%d pre=%d post=%d any=%s drawable=%s focus=%s mode=%d render_loop=%s bench=%s %s"
			% [
				loops,
				pre,
				post,
				_any_window(),
				DisplayServer.window_can_draw(),
				DisplayServer.window_is_focused(),
				DisplayServer.window_get_mode(),
				RenderingServer.is_render_loop_enabled(),
				bench.get("state") if bench != null else "-",
				numbers
			]
		)
	)


func _any_window() -> bool:
	for id in DisplayServer.get_window_list():
		if DisplayServer.window_can_draw(id):
			return true
	return false


func _mark(line: String) -> void:
	print(line)
	if output != null:
		output.store_line(line)
		output.flush()
