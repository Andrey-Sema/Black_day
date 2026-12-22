extends SceneTree
## Draw calls of the countryside (living countryside, docs/art/COUNTRYSIDE.md): a story
## scene opens as tools/field_shot.gd does, the camera takes the whole locality in (--zoom,
## --view), and the frame's draw calls are averaged over FRAMES frames with the countryside
## (Countryside and its life) shown, then hidden: the difference is its share.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/country_draw_calls.gd -- --story=white_mill [--zoom=0.3] [--view=900,0]
## Prints one Markdown row: scene, frame total, countryside share, items it draws.

const FRAMES: int = 30
const SETTLE: int = 10

var _story := ""
var _zoom := 0.3
var _view := Vector2(900, 0)
var _frames := 0
var _sandbox: Node2D
var _country: Node2D
var _shown := PackedInt64Array()
var _hidden := PackedInt64Array()
## --parts: then the countryside's own drawing and each of its children hidden in turn.
var _parts: bool = false
var _part_calls := PackedInt64Array()


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--story="):
			_story = arg.trim_prefix("--story=")
		elif arg == "--parts":
			_parts = true
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split_floats(",")
			if parts.size() == 2:
				_view = Vector2(parts[0], parts[1])
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 6:
		var hud := _sandbox.get("_hud") as Object
		(hud.get("menu") as Object).call("choose", &"story")
		if not _story.is_empty():
			_unlock()
			(_sandbox.get("_story") as Object).call("request", "deploy", _story)
	if _frames == 40:
		(_sandbox.get("_story") as Object).set("open", false)
		(_sandbox.get("_hud") as CanvasLayer).visible = false
		(_sandbox.get("ticker") as FixedTicker).paused = true
		_aim()
		var found := root.find_children("*", "Countryside", true, false)
		_country = found[0] as Node2D if not found.is_empty() else null
	var start := 40 + SETTLE
	if _frames > start and _frames <= start + FRAMES:
		_shown.append(_calls())
	if _frames == start + FRAMES and _country != null:
		_country.visible = false
	if _frames > start + FRAMES + SETTLE and _frames <= start + 2 * FRAMES + SETTLE:
		_hidden.append(_calls())
	var done := start + 2 * FRAMES + SETTLE
	if _frames == done:
		_report()
		if not _parts or _country == null:
			return true
		_country.visible = true
	return _frames > done and _part(_frames - done - 1)


## One part of the countryside hidden for SETTLE + FRAMES frames after [param step]: its own
## drawing first (its children stay), then each child. Returns true once all are measured.
func _part(step: int) -> bool:
	var parts: Array[CanvasItem] = [_country]
	for child in _country.get_children():
		if child is CanvasItem:
			parts.append(child as CanvasItem)
	var index := step / (SETTLE + FRAMES)
	if index >= parts.size():
		return true
	var phase := step % (SETTLE + FRAMES)
	var part := parts[index]
	if phase == 0:
		_part_calls.clear()
		if index > 0:
			parts[index - 1].self_modulate.a = 1.0
			parts[index - 1].visible = true
		if index == 0:
			part.self_modulate.a = 0.0  # hides its own stamps, not its children
		else:
			part.visible = false
	elif phase >= SETTLE:
		_part_calls.append(_calls())
	if phase == SETTLE + FRAMES - 1:
		var name := "own drawing" if index == 0 else str(part.name) + " " + part.get_class()
		print("  without %s: %.1f" % [name, _mean(_part_calls)])
	return false


func _calls() -> int:
	return RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
	)


func _report() -> void:
	var shown := _mean(_shown)
	var hidden := _mean(_hidden)
	var items := 0
	var herds := 0
	if _country != null:
		var plan: CountrysideLayout.Plan = _country.get("plan")
		if plan != null:
			items = plan.items.size()
			herds = plan.herds.size()
	print(
		(
			"| %s | %.1f | %.1f | %.1f | %d | %d |"
			% [_story, shown, hidden, shown - hidden, items, herds]
		)
	)


static func _mean(values: PackedInt64Array) -> float:
	var total := 0
	for value in values:
		total += value
	return float(total) / maxi(1, values.size())


func _unlock() -> void:
	var flow := _sandbox.get("_story") as Object
	var story := (_sandbox.get("db") as Object).get("story") as Object
	var profile: Object = (load("res://src/sim/story/story_profile.gd") as GDScript).new()
	profile.set("name", "country-draw-calls")
	flow.set("profile", profile)
	for id: String in story.get("nodes") as Dictionary:
		var next := story.call("next_after", id) as PackedStringArray
		if _story in next:
			profile.set("completed", PackedStringArray([id]))
			return


func _aim() -> void:
	var world: SimWorld = _sandbox.get("world")
	if world == null or world.siege == null:
		return
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(BattleSpace.project(wall.center(wall.segments[wall.gate_index])) + _view)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
