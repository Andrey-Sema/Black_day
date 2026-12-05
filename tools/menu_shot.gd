extends SceneTree
## Dev: a screenshot of the title menu (or the pause menu over a battle).
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/menu_shot.gd -- --out=/tmp/menu.png --locale=ru [--page=settings] [--pause]

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var _frames := 0
var _out := "/tmp/menu.png"
var _page := &""
var _pause := false
var _locale := ""
var _scene: Node


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			_locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--page="):
			_page = StringName(arg.trim_prefix("--page="))
		elif arg == "--pause":
			_pause = true
	_scene = (load(SCENE) as PackedScene).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	# The HUD is reached by name: its class needs the autoloads, which a -s script compiles
	# before.
	var menu: Object = (_scene.get("_hud") as Object).get("menu")
	if _frames == 4 and not _locale.is_empty():
		TranslationServer.set_locale(_locale)
	if _frames == 6 and _pause:
		menu.call("choose", &"commander")
	if _frames == 40 and _pause:
		menu.call("open", 1)  # GameMenu.Mode.PAUSE
	if _frames == 44 and not _page.is_empty():
		menu.call("show_page", _page)
	if _frames == 90:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return false
