extends SceneTree
## Capture a fixed real expedition preparation screen in GL Compatibility.
## godot --path . --rendering-driver opengl3 -s tools/story_camp_shot.gd -- --out=/tmp/camp.png

var _out := "/tmp/camp.png"
var _locale := "ru"
var _zoom := 1.12
var _ruined := false
var _busy := false
var _frames: int = 0
var _sandbox: Node2D
var _focus := Vector2.ZERO


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--locale="):
			_locale = arg.trim_prefix("--locale=")
		elif arg.begins_with("--zoom="):
			_zoom = clampf(arg.trim_prefix("--zoom=").to_float(), 0.5, 2.0)
		elif arg == "--ruined":
			_ruined = true
		elif arg == "--busy":
			_busy = true
	root.size = Vector2i(1600, 900)
	var scene := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	_sandbox = scene.instantiate() as Node2D
	root.add_child(_sandbox)
	TranslationServer.set_locale(_locale)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 8 and not _prepare():
		quit(1)
		return true
	if _frames == 12:
		Input.warp_mouse(Vector2(root.size) * 0.5)
	if _frames >= 12 and is_instance_valid(_sandbox):
		var camera := _sandbox.get("_camera") as BattleCamera
		camera.zoom = Vector2.ONE * _zoom
		camera.center_on(_focus)
	if _frames == 25:
		var error := root.get_texture().get_image().save_png(_out)
		if error != OK:
			printerr("Could not save the screenshot: ", error_string(error))
			quit(1)
		_sandbox.queue_free()
	return _frames >= 30


func _prepare() -> bool:
	var db: GameDB = _sandbox.get("db")
	var story := _sandbox.get("_story") as Object
	var profile: StoryProfile = story.get("profile")
	profile.completed = PackedStringArray([db.story.start])
	var state := profile.prepare(db, "ridge_pass")
	if state == null:
		printerr("Could not prepare the screenshot fixture.")
		return false
	state.seed_value = 71
	story.set("open", false)
	var hud := _sandbox.get("_hud") as Object
	var settings := hud.get("options") as GameOptions
	settings.language = _locale
	TranslationServer.set_locale(_locale)
	settings.show_fps = false
	_sandbox.call("_apply_preferences")
	(hud.get("status") as CanvasItem).hide()
	(hud.get("menu") as CanvasItem).hide()
	(hud.get("guide") as Object).call("finish")
	(hud.get("first_sight") as Object).call("dismiss")
	var campaign := _sandbox.get("_campaign") as Object
	campaign.set("state", state)
	campaign.set("db", db)
	_sandbox.call("_open_scenario")
	var world: SimWorld = _sandbox.get("world")
	var camp := world.assault_player.field_camp
	var area := StoryFieldCamp.zone(world)
	var center := area.get_center()
	for i in StoryFieldCamp.BUILDINGS.size():
		var kind := StoryFieldCamp.BUILDINGS[i]
		var desired := center + Vector2((-1 if i % 2 == 0 else 1) * 205, (i - 1.5) * 150)
		var at := _clear_site(world, camp, kind, desired)
		var why := ExpeditionPlan.buy(state, world, kind, at)
		if not why.is_empty():
			printerr("Could not place the screenshot fixture: ", why)
			return false
		_focus += BattleSpace.project(at)
	_focus /= StoryFieldCamp.BUILDINGS.size()
	_sandbox.call("_open_scenario")
	var built: SimWorld = _sandbox.get("world")
	if _ruined:
		for work: SiegeMachine in built.assault_player.field_camp.entries.values():
			work.destroy()
	elif _busy:
		var field_camp := built.assault_player.field_camp
		var depot: SiegeMachine = field_camp.entries[&"warehouse"]
		depot.damage(roundi(depot.max_hp * 0.6))
		var infirmary: SiegeMachine = field_camp.entries[&"infirmary"]
		var barracks: SiegeMachine = field_camp.entries[&"barracks"]
		built.spawn_squad(&"swordsman", 1, depot.pos + Vector2(-47, 40), Vector2.UP)
		built.spawn_squad(&"pikeman", 1, infirmary.pos + Vector2(-44, 30), Vector2.RIGHT)
		built.spawn_squad(&"archer", 1, barracks.pos + Vector2(60, -64), Vector2.UP)
	return true


static func _clear_site(
	world: SimWorld, camp: StoryFieldCamp, kind: StringName, desired: Vector2
) -> Vector2:
	for distance in 4:
		for row in range(-distance, distance + 1):
			for column in range(-distance, distance + 1):
				var at := desired + Vector2(column, row) * 120.0
				if camp.blocker(world, kind, at).is_empty():
					return at
	return Vector2.INF
