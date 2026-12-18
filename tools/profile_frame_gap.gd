extends SceneTree
## Where the main thread spends a battle frame outside the battle scene's own _process.
## Runs the regular benchmark scenario (src/core/bench/bench_run.gd) and stamps every step of
## Godot's main loop during its measured battle window, then prints the mean per frame:
##   after_draw   end of drawing -> first physics step (input, audio, frame pacing)
##   physics      physics steps of this frame
##   tree_head    start of SceneTree.process -> first node _process (deferred flush, transforms)
##   nodes_before first node _process -> the battle scene's _process
##   battle       the battle scene's _process (FrameHistory stages)
##   nodes_after  the battle scene's _process end -> last node _process
##   deferred     deferred calls after _process: queued CanvasItem._draw, call_deferred
##   tree_tail    delete queue, idle callbacks, timers, tweens, servers -> frame_pre_draw
##   draw         frame_pre_draw -> frame_post_draw (RenderingServer)
## then the battle scene's own stages (FrameHistory.STAGES), the frame's p50/p95/p99 and the
## mean of the frames that showed a new simulation tick apart from the others,
## and the processing nodes after the battle scene, by class/script.
## --gap-no-render: keep the main window from rasterizing (CanvasItem._draw still runs). A
## software renderer (llvmpipe) otherwise holds a frame for ~0.25 s, so every frame gets a
## new tick and redraws "on a new tick" look like per-frame work.
## --gap-redraws: split "deferred" by canvas item. Every CanvasItem's draw signal comes just
## before its _draw(), so the time to the next one is that item's redraw (and its clear).
## Needs a window (xvfb-run on Linux) and a clean user folder, as every bench run:
##   XDG_DATA_HOME=$(mktemp -d) xvfb-run -a godot --path . --rendering-driver opengl3 \
##     -s res://tools/profile_frame_gap.gd -- \
##     --bench=res://tools/bench/scenarios/raven_keep_day1.json --bench-out=/tmp/gap

const PARTS: Array[String] = [
	"after_draw",
	"physics",
	"tree_head",
	"nodes_before",
	"battle",
	"nodes_after",
	"deferred",
	"tree_tail",
	"draw",
]

## Game classes are reached through get(): this script compiles before the autoloads exist.
var _bench: Node
var _history: Object
var _battle_state: int = -1
var _first: Node
var _last: Node
var _post_prev: int = -1
var _physics_at: int = -1
var _process_at: int = -1
var _first_at: int = -1
var _last_at: int = -1
var _flush_at: int = -1
var _pre_at: int = -1
var _totals := PackedInt64Array()
## The battle scene's stages (FrameHistory._parts) summed over the counted frames.
var _stage_totals := PackedInt64Array()
var _stage_names: Array = []
var _frame_usec := PackedInt64Array()
var _tick_frames: int = 0
var _tick_usec: int = 0
var _held_frames: int = 0
var _last_tick: int = -1
var _frames: int = 0
var _skipped: int = 0
var _active: bool = false
var _done: bool = false
var _no_render: bool = false
var _redraws: bool = false
var _hooked := {}
var _label_index := {}
var _labels: Array[String] = []
var _label_usec := PackedInt64Array()
var _label_calls := PackedInt64Array()
var _draw_ids := PackedInt32Array()
var _draw_at := PackedInt64Array()
var _deferred_before: int = 0
var _early_draws: int = 0
var _name_digits := RegEx.create_from_string("^@|@\\d+$")


class Stamp:
	extends Node
	var at: int = -1
	var on_process: Callable

	func _process(_delta: float) -> void:
		at = Time.get_ticks_usec()
		if on_process.is_valid():
			on_process.call()


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("profile_frame_gap needs a window: run it under xvfb-run")
		quit(1)
		return
	_totals.resize(PARTS.size())
	_no_render = OS.get_cmdline_user_args().has("--gap-no-render")
	_redraws = OS.get_cmdline_user_args().has("--gap-redraws")
	var scene := str(ProjectSettings.get_setting("application/run/main_scene"))
	if change_scene_to_file(scene) != OK:
		push_error("Unable to load the game's main scene")
		quit(1)
		return
	_first = Stamp.new()
	_first.name = "GapFirst"
	_first.process_priority = -2147483648
	_last = Stamp.new()
	_last.name = "GapLast"
	_last.process_priority = 2147483647
	(_last as Stamp).on_process = _queue_flush_stamp
	root.add_child.call_deferred(_first)
	root.add_child.call_deferred(_last)
	process_frame.connect(_on_process_frame)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)


func _physics_process(_delta: float) -> bool:
	if _physics_at < 0:
		_physics_at = Time.get_ticks_usec()
	return false


func _process(_delta: float) -> bool:
	_process_at = Time.get_ticks_usec()
	if _bench == null:
		_bench = root.find_child("BenchRun", true, false)
		if _bench != null:
			var states: Dictionary = (_bench.get_script() as Script).get_script_constant_map()
			_battle_state = (states["State"] as Dictionary)["BATTLE"]
	return false


func _on_process_frame() -> void:
	if _bench != null and _history == null:
		var review: Object = _bench.get_parent().get("_review")
		if review != null:
			_history = review.get("frame_history")


func _queue_flush_stamp() -> void:
	_last_at = Time.get_ticks_usec()
	_stamp_flush.call_deferred()


func _stamp_flush() -> void:
	_flush_at = Time.get_ticks_usec()


func _on_pre_draw() -> void:
	_pre_at = Time.get_ticks_usec()


func _on_post_draw() -> void:
	var now := Time.get_ticks_usec()
	var measuring: bool = _bench != null and _bench.get("state") == _battle_state
	if measuring and _history != null:
		if not _active:
			if _no_render:
				RenderingServer.viewport_set_active(root.get_viewport_rid(), false)
			if _redraws:
				_hook_tree()
			print("GAP_WINDOW_BEGIN")  # for -d --profiling logs (tools/frame_gap_scripts.py)
		_active = true
		_add_frame(now)
	elif _active and not _done:
		_done = true
		print("GAP_WINDOW_END")
		_report()
		quit(0)
	_post_prev = now
	_physics_at = -1


func _add_frame(post: int) -> void:
	var first := (_first as Stamp).at
	var battle_start: int = _history.get("_last_usec")
	var battle_end: int = _history.get("_stage_start")
	var start := _physics_at if _physics_at >= 0 else _process_at
	var points: Array[int] = [
		_post_prev,
		start,
		_process_at,
		first,
		battle_start,
		battle_end,
		_last_at,
		_flush_at,
		_pre_at,
		post
	]
	if _physics_at < 0:
		points[1] = _process_at
	for i in range(1, points.size()):
		if points[i - 1] < 0 or points[i] < points[i - 1]:
			_skipped += 1
			return
	for i in PARTS.size():
		_totals[i] += points[i + 1] - points[i]
	_frames += 1
	_add_stages(post - points[0])
	_add_redraws()


func _add_stages(frame: int) -> void:
	_frame_usec.append(frame)
	var parts: PackedInt64Array = _history.get("_parts")
	if _stage_totals.is_empty():
		_stage_totals.resize(parts.size())
		_stage_names = (_history.get_script() as Script).get_script_constant_map()["STAGES"]
	for i in mini(parts.size(), _stage_totals.size()):
		_stage_totals[i] += parts[i]
	if parts.size() > 0 and parts[parts.size() - 1] > 0:
		_held_frames += 1
	var world: Object = _bench.get_parent().get("world")
	var tick: int = world.get("tick") if world != null else -1
	if _last_tick >= 0 and tick != _last_tick:
		_tick_frames += 1
		_tick_usec += frame
	_last_tick = tick


func _report_stages() -> void:
	var line := "  battle stages:"
	for i in _stage_totals.size():
		line += " %s %.3f" % [_stage_names[i], _stage_totals[i] / 1000.0 / _frames]
	print(line + " ms")
	var sorted := _frame_usec.duplicate()
	sorted.sort()
	var at := func(share: float) -> float:
		return sorted[mini(sorted.size() - 1, int(share * sorted.size()))] / 1000.0
	var others := _frames - _tick_frames
	print(
		(
			(
				"  frame p50 %.3f  p95 %.3f  p99 %.3f ms · held %d · new tick %d frames %.3f ms"
				+ " · others %.3f ms"
			)
			% [
				at.call(0.5),
				at.call(0.95),
				at.call(0.99),
				_held_frames,
				_tick_frames,
				_tick_usec / 1000.0 / maxi(1, _tick_frames),
				(_total_usec() - _tick_usec) / 1000.0 / maxi(1, others),
			]
		)
	)


func _total_usec() -> int:
	var total := 0
	for value in _frame_usec:
		total += value
	return total


func _add_redraws() -> void:
	var count := _draw_at.size()
	var first := -1
	for i in count:
		var at := _draw_at[i]
		if at < _last_at or at > _flush_at:
			_early_draws += 1
			continue
		if first < 0:
			first = at
		var until := _flush_at if i + 1 >= count else mini(_draw_at[i + 1], _flush_at)
		var index := _draw_ids[i]
		_label_usec[index] += until - at
		_label_calls[index] += 1
	if first >= 0:
		_deferred_before += first - _last_at
	_draw_ids.clear()
	_draw_at.clear()


func _hook_tree() -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		_hook(node)
		for child in node.get_children():
			stack.append(child)
	node_added.connect(_hook)


func _hook(node: Node) -> void:
	var item := node as CanvasItem
	if item == null or _hooked.has(item.get_instance_id()):
		return
	_hooked[item.get_instance_id()] = true
	var label := _label_of(item)
	if not _label_index.has(label):
		_label_index[label] = _labels.size()
		_labels.append(label)
		_label_usec.append(0)
		_label_calls.append(0)
	var index: int = _label_index[label]
	# Painters connected to draw (BattleFeedback's layers) run before a later connection:
	# connect the stamp first, then theirs again, so their time is theirs.
	var painters := item.get_signal_connection_list(&"draw")
	for link in painters:
		var painter: Callable = link.callable
		item.draw.disconnect(painter)
	item.draw.connect(_on_draw.bind(index))
	for link in painters:
		var painter: Callable = link.callable
		var flags: int = link.flags
		item.draw.connect(painter, flags)


func _on_draw(index: int) -> void:
	_draw_at.append(Time.get_ticks_usec())
	_draw_ids.append(index)


## Script file (or class), the node's name without generated numbers, and the parent's.
func _label_of(node: Node) -> String:
	var name := _name_digits.sub(str(node.name), "", true)
	var parent := node.get_parent()
	var above := "" if parent == null else _name_digits.sub(str(parent.name), "", true)
	return "%s %s < %s %s" % [_script_of(node), name, _script_of(parent), above]


func _script_of(node: Node) -> String:
	if node == null:
		return "-"
	var script := node.get_script() as Script
	if script == null:
		return node.get_class()
	if not script.resource_path.is_empty():
		return script.resource_path.get_file()
	# An inner class: named by the constant that holds it in the nearest script above.
	var above := node.get_parent()
	while above != null:
		var outer := above.get_script() as Script
		if outer != null:
			var constants := outer.get_script_constant_map()
			for key: String in constants:
				if is_same(constants[key], script):
					return "%s/%s" % [_script_of(above), key]
		above = above.get_parent()
	return _script_of(node.get_parent()) + "/inner"


func _report() -> void:
	if _frames == 0:
		print("profile_frame_gap: no valid battle frames (skipped %d)" % _skipped)
		return
	var total := 0
	for value in _totals:
		total += value
	print(
		(
			"profile_frame_gap: %d battle frames (%d skipped), mean frame %.3f ms"
			% [_frames, _skipped, total / 1000.0 / _frames]
		)
	)
	for i in PARTS.size():
		print(
			(
				"  %-13s %7.3f ms  %5.1f%%"
				% [PARTS[i], _totals[i] / 1000.0 / _frames, 100.0 * _totals[i] / total]
			)
		)
	_report_stages()
	if _redraws:
		_report_redraws()
	_list_processing()


func _report_redraws() -> void:
	var order: Array[int] = []
	for i in _labels.size():
		if _label_calls[i] > 0:
			order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return _label_usec[a] > _label_usec[b])
	var sum := 0
	for i in order:
		sum += _label_usec[i]
	print(
		(
			"  redraws in deferred: %.3f ms/frame (%.3f before the first; %d outside the flush)"
			% [sum / 1000.0 / _frames, _deferred_before / 1000.0 / _frames, _early_draws]
		)
	)
	print("    ms/frame  calls/frame  us/call  canvas item")
	for i: int in order.slice(0, 40):
		print(
			(
				"    %7.3f  %10.2f  %8.1f  %s"
				% [
					_label_usec[i] / 1000.0 / _frames,
					float(_label_calls[i]) / _frames,
					float(_label_usec[i]) / _label_calls[i],
					_labels[i]
				]
			)
		)


## Nodes that run _process or internal processing every frame, by class or script.
func _list_processing() -> void:
	var counts := {}
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if not node.can_process():
			continue
		var kinds: Array[String] = []
		if node.is_processing():
			kinds.append("process")
		if node.is_processing_internal():
			kinds.append("internal")
		if node.is_physics_processing():
			kinds.append("physics")
		if kinds.is_empty():
			continue
		var script := node.get_script() as Script
		var label := node.get_class()
		if script != null:
			label = script.resource_path.get_file()
		var key := "%s [%s]" % [label, ",".join(kinds)]
		var seen: int = counts.get(key, 0)
		counts[key] = seen + 1
	print("  processing nodes:")
	var keys := counts.keys()
	keys.sort()
	for key: String in keys:
		var count: int = counts[key]
		print("    %4d  %s" % [count, key])
