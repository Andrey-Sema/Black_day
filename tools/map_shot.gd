extends SceneTree
## Dev: a screenshot of the story campaign map (StoryPanel), for map art acceptance.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/map_shot.gd -- --out=/tmp/map.png [--locale=ru]

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var _frames := 0
var _out := "/tmp/map.png"
var _scene: Node
var _locale := ""
var _act := 1


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			_locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--act="):
			_act = arg.trim_prefix("--act=").to_int()
	_scene = (load(SCENE) as PackedScene).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	# The HUD is reached by name: its class needs the autoloads, which a -s script compiles
	# before.
	var menu: Object = (_scene.get("_hud") as Object).get("menu")
	if _frames == 4 and not _locale.is_empty():
		TranslationServer.set_locale(_locale)
	if _frames == 6:
		menu.call("choose", &"story")
	if _frames == 45 and _act > 1:
		var panel: Object = (_scene.get("_hud") as Object).get("story")
		panel.call("_choose_act", _act)
	if _frames == 90:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return false
