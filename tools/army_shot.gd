extends SceneTree
## Dev: a clean shot of soldiers in the real battle scene, to compare their art before and after
## a change (no interface).
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 --fixed-fps 30 \
##       -s tools/army_shot.gd -- --zoom=1.7 --ticks=60 --out=/tmp/army.png
## Before the gate, our line (team 0) meets theirs (team 1): five kinds each, one squad per
## kind, facing each other. --ticks= lets them close and fight before the shot (the battle
## pauses then); --view=dx,dy moves the camera (field px).
## (Classes of the view are not named here: this script compiles before the autoloads they need.)
## --fixed-fps 30 makes the shot repeatable: the same tick, the same poses, before and after.

const OURS: Array[StringName] = [&"swordsman", &"pikeman", &"arquebusier", &"archer", &"billman"]
const THEIRS: Array[StringName] = [
	&"militia", &"spearman", &"crossbowman", &"halberdier", &"orc_raider"
]

var _out := "/tmp/army.png"
var _zoom := 1.7
var _ticks := 60
var _view := Vector2.ZERO
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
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
	if _frames == 30:
		_open_story()
	if _frames == 50:
		_stage()
	if _frames == 52:
		(_sandbox.get("ticker") as FixedTicker).paused = false
	if _frames == 52 + _ticks / 2:
		(_sandbox.get("ticker") as FixedTicker).paused = true
	if _frames == 80 + _ticks / 2:
		print("army_shot: tick ", (_sandbox.get("world") as SimWorld).tick)
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return false


## Opens the first day of Raven Keep as the story does: the battle goes to the C++ owner.
func _open_story() -> void:
	var profile := StoryProfile.new()
	var db: GameDB = _sandbox.get("db")
	var state := profile.prepare(db, "raven_keep")
	var story: Object = _sandbox.get("_story")
	story.set("profile", profile)
	story.set("open", false)
	var campaign: Object = _sandbox.get("_campaign")
	campaign.set("state", state)
	campaign.set("db", db)
	_sandbox.call("_open_scenario")
	((_sandbox.get("_hud") as Object).get("menu") as CanvasItem).hide()
	campaign.call("receive", "advance", "")


func _stage() -> void:
	(_sandbox.get("runner") as Object).call("collect")
	var world: SimWorld = _sandbox.get("world")
	(_sandbox.get("_story") as Object).set("open", false)
	(_sandbox.get("_hud") as CanvasLayer).visible = false
	var ticker: FixedTicker = _sandbox.get("ticker")
	ticker.paused = true
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var front := Vector2(wall.x + 260.0, gate.center())
	for i in OURS.size():
		var y := (float(i) - 2.0) * 70.0
		world.spawn_squad(OURS[i], 0, front + Vector2(-20.0, y), Vector2.RIGHT)
		world.spawn_squad(THEIRS[i], 1, front + Vector2(60.0, y), Vector2.LEFT)
	# No speech bubbles and no hover card over the soldiers being compared.
	((_sandbox.get("_feedback") as Object).get("talk") as Object).set("intensity", 0)
	Input.warp_mouse(Vector2(1300.0, 160.0))
	var camera: Camera2D = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	camera.call("center_on", BattleSpace.project(front + Vector2(20.0, 0.0) + _view))
