extends SceneTree
## Dev: screenshot of the keep's wall beside the player's field walls (along and across the
## field), for wall art acceptance: every wall should read as one masonry.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/wall_shot.gd -- --out=/tmp/walls.png --zoom=1.0 [--shift=240]

var _out := "/tmp/walls.png"
var _zoom := 1.0
## Field px the camera centres right of the keep wall at the gate (--shift=; 0 frames the gate).
var _shift := 240.0
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--shift="):
			_shift = arg.trim_prefix("--shift=").to_float()
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 30:
		_stage()
	if _frames == 60:
		_aim()
	if _frames == 70:
		root.get_texture().get_image().save_png(_out)
		return true
	return false


func _stage() -> void:
	var runner: SimRunner = _sandbox.get("runner")
	runner.collect()
	var world: SimWorld = _sandbox.get("world")
	(_sandbox.get("_story") as Object).set("open", false)
	(_sandbox.get("_hud") as CanvasLayer).visible = false
	(_sandbox.get("ticker") as FixedTicker).paused = true
	var siege := world.siege
	var wall := siege.fortress
	var gate := wall.segments[wall.gate_index].center()
	var length := siege.catalog.number("field_wall_length")
	for i in 4:  # a wall along the keep's, 420 px before it
		siege.works.build_wall(Vector2(wall.x + 420.0, gate - 260.0 + i * length), false)
	for i in 3:  # and a wall across the field from its end
		siege.works.build_wall(
			Vector2(wall.x + 420.0 + length * (i + 0.5), gate + 260.0 + 20.0), true
		)
	var damaged := siege.works.walls[1]
	damaged.hp = damaged.max_hp / 2


func _aim() -> void:
	var world: SimWorld = _sandbox.get("world")
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	camera.center_on(
		BattleSpace.project(Vector2(wall.x + _shift, wall.segments[wall.gate_index].center()))
	)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
