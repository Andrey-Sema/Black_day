extends SceneTree
## Dev: a clean screenshot of a story scene's battlefield (no interface), for environment art.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/field_shot.gd -- --story=sable_ford --zoom=0.35 --view=600,0 --out=/tmp/f.png
## --story= picks the scene (empty: the first campaign siege), --view=dx,dy moves the camera
## from the gate in projected px, --zoom= sets the camera zoom, --ticks= lets the battle run
## before the shot (townsfolk, wind and smoke move).

var _out := "/tmp/field.png"
var _story := ""
var _zoom := 0.35
var _view := Vector2(600.0, 0.0)
var _ticks := 0
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--story="):
			_story = arg.trim_prefix("--story=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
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
	if _frames == 40 + _ticks / 4 + 10:
		(_sandbox.get("ticker") as FixedTicker).paused = true
		_aim()
	if _frames == 40 + _ticks / 4 + 30:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return false


## The shot needs no earned route: a fresh profile that has just finished a scene before it.
func _unlock() -> void:
	# Story classes are reached by name: they need the autoloads, compiled after this script.
	var flow := _sandbox.get("_story") as Object
	var story := (_sandbox.get("db") as Object).get("story") as Object
	var profile: Object = (load("res://src/sim/story/story_profile.gd") as GDScript).new()
	profile.set("name", "field-shot")
	flow.set("profile", profile)
	for id: String in story.get("nodes") as Dictionary:
		var next := story.call("next_after", id) as PackedStringArray
		if _story in next:
			profile.set("completed", PackedStringArray([id]))
			return


func _aim() -> void:
	var world: SimWorld = _sandbox.get("world")
	if world == null or world.siege == null:
		push_warning("field_shot: no siege on the field")
		return
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	print(
		"field ",
		BattleSpace.PROJECTION * world.bounds,
		" wall ",
		wall.bounds,
		" gate ",
		BattleSpace.project(wall.center(wall.segments[wall.gate_index])),
		" camera ",
		camera.field
	)
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(BattleSpace.project(wall.center(wall.segments[wall.gate_index])) + _view)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
