extends SceneTree
## Capture the actual Raven Keep defense after the human director has pitched its camp.
## godot --path . --rendering-driver opengl3 -s tools/faction_camp_shot.gd --
##   --out=/tmp/raven-camp.png
## The corresponding player camp uses tools/story_camp_shot.gd (Ridge Pass).
## --zoom=1.0 / --zoom=0.65; optional --hud to keep the game interface.

var _out := "/tmp/raven-camp.png"
var _zoom := 1.0
var _hud_visible := false
var _sandbox: Node2D
var _frames := 0
var _capturing := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = clampf(arg.trim_prefix("--zoom=").to_float(), 0.5, 2.0)
		elif arg == "--hud":
			_hud_visible = true
	root.size = Vector2i(1600, 900)
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	_sandbox = scene.instantiate() as Node2D
	root.add_child(_sandbox)
	TranslationServer.set_locale("ru")


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 8 and not _prepare():
		quit(1)
		return true
	if _frames > 8 and _capturing == 0:
		(_sandbox.get("ticker") as FixedTicker).paused = false
		var world := _sandbox.get("world") as SimWorld
		if world.camp != null and world.camp.building_ids.size() > 0:
			(_sandbox.get("ticker") as FixedTicker).paused = true
			if not _focus(world):
				quit(2)
				return true
			_capturing = _frames
	if _capturing > 0 and _frames == _capturing + 14:
		var image := root.get_texture().get_image()
		if image == null or image.save_png(_out) != OK:
			printerr("Unable to save a graphical viewport image.")
			quit(3)
		return true
	if _frames >= 900:
		printerr("The Raven Keep director did not pitch any camp buildings.")
		quit(4)
		return true
	return false


func _prepare() -> bool:
	var story := _sandbox.get("_story") as Object
	var profile: StoryProfile = StoryProfile.new()
	var db := _sandbox.get("db") as GameDB
	var state := profile.prepare(db, "raven_keep")
	if state == null:
		printerr("Could not prepare Raven Keep.")
		return false
	story.set("profile", profile)
	story.set("open", false)
	var hud := _sandbox.get("_hud") as CanvasLayer
	hud.visible = _hud_visible
	(hud.get("menu") as CanvasItem).hide()
	(hud.get("guide") as Object).call("finish")
	(hud.get("first_sight") as Object).call("dismiss")
	var campaign := _sandbox.get("_campaign") as Object
	campaign.set("state", state)
	campaign.set("db", db)
	_sandbox.call("_open_scenario")
	campaign.call("receive", "advance", "")
	(_sandbox.get("ticker") as FixedTicker).paused = false
	Input.warp_mouse(Vector2(root.size) * 0.5)
	return true


func _focus(world: SimWorld) -> bool:
	var center := Vector2.ZERO
	var count := 0
	for machine in world.siege.machines:
		if machine.id in world.camp.building_ids:
			center += SiegeView.machine_position(machine)
			count += 1
	if count == 0:
		return false
	var layer := _sandbox.get("_landscape") as LandscapeLayer
	if layer.camp_kit != CampFactionArt.Kit.SARVEN:
		printerr("Raven Keep is drawing the legacy kit.")
		return false
	var camera := _sandbox.get("_camera") as BattleCamera
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(center / count)
	print("Raven Keep / SARVEN / tick ", world.tick, " / ", count, " real director buildings")
	return true
