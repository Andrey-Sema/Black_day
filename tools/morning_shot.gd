extends SceneTree
## Dev: screenshot of the first campaign morning as a new player sees it (tutorial on).
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s tools/morning_shot.gd -- \
##       --out=/tmp/morning --locale=ru --frames=90
## Saves <out>.png.

var _out := "/tmp/morning"
var _frames := 0
var _shot_at := 90
var _sandbox: Node2D


func _initialize() -> void:
	var locale := "en"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--frames="):
			_shot_at = maxi(40, arg.trim_prefix("--frames=").to_int())
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)
	TranslationServer.set_locale(locale)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 30:
		(_sandbox.get("_story") as Object).set("open", false)
		var hud := _sandbox.get("_hud") as Object
		(hud.get("menu") as CanvasItem).visible = false
		var guide := hud.get("guide") as Tutorial
		guide.restart()
	if _frames == _shot_at - 10:
		var hint := (_sandbox.get("_hud") as Object).get("first_sight") as FirstSight
		hint.dismiss()  # the hero's hint: show the tutorial behind it
	if _frames == _shot_at:
		root.get_texture().get_image().save_png("%s.png" % _out)
		return true
	return false
