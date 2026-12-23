extends SceneTree
## Dev: the test mode from the title menu: its map, a chapter's morning and a battle where a
## northern column has been ordered. Three screenshots.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/trial_shot.gd -- --out=/tmp/trial [--locale=ru] [--scene=white_mill]

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var _frames := 0
var _out := "/tmp/trial"
var _locale := ""
var _chapter := "white_mill"
var _scene: Node


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			_locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--scene="):
			_chapter = arg.trim_prefix("--scene=")
	_scene = (load(SCENE) as PackedScene).instantiate()
	root.add_child(_scene)


func _process(_delta: float) -> bool:
	_frames += 1
	# By name: the HUD's class needs the autoloads, which a -s script compiles before.
	var hud: Object = _scene.get("_hud")
	var panel: Object = hud.get("trial")
	match _frames:
		4:
			if not _locale.is_empty():
				TranslationServer.set_locale(_locale)
		6:
			(hud.get("menu") as Object).call("choose", &"trial")
		50:
			_shot("map")
			panel.emit_signal("scene_requested", _chapter)
		90:
			panel.emit_signal("campaign_requested", "trial_gold", 12345)
			panel.emit_signal("battle_requested", 1, 9000, 1)
		110:
			_shot("morning")
			var campaign: Object = _scene.get("_campaign")
			campaign.call("receive", "advance", "")
		230:
			_shot("battle")
			var world: Object = _scene.get("world")
			print("tick %s, notice: %s" % [world.get("tick"), _notice(panel)])
			return true
	return false


func _notice(panel: Object) -> String:
	return str((panel.get("_notice") as Object).get("text"))


func _shot(name: String) -> void:
	var path := "%s_%s.png" % [_out, name]
	root.get_texture().get_image().save_png(path)
	print("saved ", path)
