extends SceneTree
## Dev: screenshot of the keep's wall beside the player's field walls (along and across the
## field), for wall art acceptance: every wall should read as one masonry.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1600x900 \
##       -s tools/wall_shot.gd -- --out=/tmp/walls.png --zoom=1.0 [--shift=240]
## Add --joins to capture flush corners, the doubled curtain and both field-wall axes.

var _out := "/tmp/walls.png"
var _zoom := 1.0
## Field px the camera centres right of the keep wall at the gate (--shift=; 0 frames the gate).
var _shift := 240.0
var _joins := false
var _focus: Array[Vector2] = []
var _frames := 0
var _sandbox: Node2D


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--joins":
			_joins = true
		elif arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
		elif arg.begins_with("--shift="):
			_shift = arg.trim_prefix("--shift=").to_float()
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	_sandbox = scene.instantiate()
	if _joins:
		_sandbox.set("scenario", 2)
	root.add_child(_sandbox)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 30:
		_stage()
	if _frames == 60:
		_aim()
	if _frames >= 70 and _frames % 10 == 0:
		var shot := root.get_texture().get_image()
		if not _joins:
			shot.save_png(_out)
			return true
		var index := (_frames - 70) / 10
		var path := "%s-%d.jpg" % [_out.get_basename(), index]
		if shot.save_jpg(path, 0.85) != OK:
			push_error("Cannot save " + path)
			return true
		if index + 1 == _focus.size():
			return true
		_aim(index + 1)
	return false


func _stage() -> void:
	var runner: SimRunner = _sandbox.get("runner")
	runner.collect()
	var world: SimWorld = _sandbox.get("world")
	(_sandbox.get("_story") as Object).set("open", false)
	(_sandbox.get("_hud") as CanvasLayer).visible = false
	(_sandbox.get("ticker") as FixedTicker).paused = true
	var siege := world.siege
	if _joins:
		(_sandbox.get("_feedback") as CanvasItem).visible = false
		(_sandbox.get("_hover") as CanvasItem).visible = false
		_stage_joins(siege)
		return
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


func _stage_joins(siege: SiegeBattle) -> void:
	var works := siege.works
	var wall := siege.fortress
	var length := siege.catalog.number("field_wall_length")
	var width := works.footprint(FieldWorks.WALL, Vector2.ZERO).size.x
	var block := wall.segments[1]
	var row := works.attached_center(block, 1)
	var start := works.snap(wall.face(block, 1, length * 0.5) + Vector2.DOWN * 20, true)
	var turn := start + Vector2(length + width, length - width) * 0.5
	var post := start + Vector2(1010, 0)
	var cross := post + Vector2(190, 0)
	var arm := cross + Vector2(0, (length + width) * 0.5)
	_focus = [start + Vector2(0, 55), post + Vector2(108, 50), start + Vector2(512, 50)]
	var vertical: Array[Vector2] = [
		row, turn, post, post + Vector2.DOWN * length, post + Vector2.RIGHT * width, arm
	]
	var horizontal: Array[Vector2] = [start, cross, cross + Vector2.UP * width]
	for at in vertical + horizontal:
		var across := at in horizontal
		var snapped := works.snap(at, across)
		if not snapped.is_equal_approx(at) or works.build_wall(snapped, across) == null:
			push_error("Bad sample at %s: %s" % [at, works.blocker(FieldWorks.WALL, at, across)])
			quit(1)
			return
	print(
		(
			"JOINS: %d legal walls, keep + row capacity %d"
			% [works.walls.size(), works.rampart_capacity(block)]
		)
	)


func _aim(index: int = 0) -> void:
	var world: SimWorld = _sandbox.get("world")
	var wall := world.siege.fortress
	var camera: BattleCamera = _sandbox.get("_camera")
	camera.zoom = Vector2.ONE * _zoom
	if _joins:
		camera.center_on(BattleSpace.project(_focus[index]))
		if index == 2:
			camera.zoom = Vector2.ONE
	else:
		camera.center_on(
			BattleSpace.project(Vector2(wall.x + _shift, wall.segments[wall.gate_index].center()))
		)
	(_sandbox.get("_landscape") as CanvasItem).queue_redraw()
