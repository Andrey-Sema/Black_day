extends SceneTree
## Dev: a screenshot of a running story defense after N ticks, to check both fronts in motion
## (western column, defenders' facing, siege engines). Unlike field_shot.gd the battle runs.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 --fixed-fps 60 \
##       -s tools/west_shot.gd -- --ticks=2400 --zoom=0.8 --view=-1150,0 --out=/tmp/w.png
## --story= picks the scene (empty: the first campaign siege); --view=dx,dy moves the camera
## from the east gate in projected px; --at=x,y centres on a field point instead (world px);
## --speed= sets the ticker time scale used to reach --ticks; --hud keeps the interface.
## Prints each team's squads near the camera with their facing, for a written check.

var _out := "/tmp/west.png"
var _story := ""
var _zoom := 0.8
var _view := Vector2(-1150.0, 0.0)
var _at := Vector2.INF
var _ticks := 2400
var _speed := 12.0
var _hud := false
var _frames := 0
var _started := -1
var _last_tick := -1
var _still := 0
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
		elif arg.begins_with("--speed="):
			_speed = maxf(1.0, arg.trim_prefix("--speed=").to_float())
		elif arg == "--hud":
			_hud = true
		elif arg.begins_with("--view="):
			var parts := arg.trim_prefix("--view=").split_floats(",")
			if parts.size() == 2:
				_view = Vector2(parts[0], parts[1])
		elif arg.begins_with("--at="):
			var parts := arg.trim_prefix("--at=").split_floats(",")
			if parts.size() == 2:
				_at = Vector2(parts[0], parts[1])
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
		(_sandbox.get("_hud") as CanvasLayer).visible = _hud
		# The morning ends as with the player's "begin" button: the day's assault starts.
		(_sandbox.get("_campaign") as Object).call("receive", "advance", "")
		var ticker := _sandbox.get("ticker") as FixedTicker
		ticker.paused = false
		ticker.time_scale = _speed
		_started = _frames
	if _started > 0 and _frames < 100000:
		var world: SimWorld = _sandbox.get("world")
		if _frames < 90000:
			(_sandbox.get("ticker") as FixedTicker).paused = false  # first-sight hints pause
		if _frames % 300 == 0:
			print("frame ", _frames, " tick ", world.tick if world != null else -1)
		if world != null:
			_still = _still + 1 if world.tick == _last_tick else 0
			_last_tick = world.tick
		if world != null and (world.tick >= _ticks or _still > 240) and _frames < 90000:
			(_sandbox.get("ticker") as FixedTicker).paused = true
			_aim(world)
			_frames = 90000
	if _frames == 90020:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return _frames > 20000 and _frames < 90000


func _unlock() -> void:
	var flow := _sandbox.get("_story") as Object
	var story := (_sandbox.get("db") as Object).get("story") as Object
	var profile: Object = (load("res://src/sim/story/story_profile.gd") as GDScript).new()
	profile.set("name", "west-shot")
	flow.set("profile", profile)
	for id: String in story.get("nodes") as Dictionary:
		var next := story.call("next_after", id) as PackedStringArray
		if _story in next:
			profile.set("completed", PackedStringArray([id]))
			return


func _aim(world: SimWorld) -> void:
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	var wall := world.siege.fortress
	var focus := BattleSpace.project(wall.center(wall.segments[wall.gate_index])) + _view
	if _at != Vector2.INF:
		focus = BattleSpace.project(_at)
	camera.center_on(focus)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
	print("tick ", world.tick, " west field ", wall.west_field, " rear_x ", wall.ring.rear_x)
	for squad in world.squads:
		if not squad.is_alive():
			continue
		var side := (
			"W"
			if squad.anchor.x < wall.ring.rear_x + 40.0
			else ("in" if squad.anchor.x < wall.x else "E")
		)
		if side == "E":
			continue
		print(
			(
				"team %d %s %s at (%d,%d) facing (%.2f,%.2f) mode %d lane %d section %d"
				% [
					squad.team,
					side,
					squad.def.id,
					int(squad.anchor.x),
					int(squad.anchor.y),
					squad.facing.x,
					squad.facing.y,
					squad.mode,
					squad.assault_lane,
					squad.wall_section,
				]
			)
		)
