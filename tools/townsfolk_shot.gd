extends SceneTree
## Dev: every painted townsperson (TownsfolkArt), as the game draws them, on a patch of grass.
##   xvfb-run -a godot --path . --rendering-driver opengl3 --resolution 1240x1740 \
##       -s tools/townsfolk_shot.gd -- \
##       --out=/tmp/folk.png [--zoom=3]
## Rows are the twelve people, columns their five colourways and then the poses (walking,
## with a sack, bucket and basket, talking, working, praying), some facing west.

var _out := "/tmp/folk.png"
var _zoom := 3.0
var _frames := 0


class Board:
	extends Node2D
	var people: Array[TownsfolkLayer.Walker] = []
	var feet: PackedVector2Array = []
	var poses: PackedInt32Array = []

	func _draw() -> void:
		draw_rect(Rect2(-40, -60, 2000, 1000), Color("7d8a4c"))
		for i in people.size():
			var person := people[i]
			TownsfolkArt.figure(self, feet[i], person.facing, person.step, poses[i], person)


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--zoom="):
			_zoom = arg.trim_prefix("--zoom=").to_float()
	var board := Board.new()
	board.scale = Vector2(_zoom, _zoom)
	board.position = Vector2(20, 60) * _zoom
	var poses: Array[int] = [
		TownsfolkArt.Pose.WALK,
		TownsfolkArt.Pose.WALK,
		TownsfolkArt.Pose.WALK,
		TownsfolkArt.Pose.WALK,
		TownsfolkArt.Pose.RUN,
		TownsfolkArt.Pose.TALK,
		TownsfolkArt.Pose.WORK,
		TownsfolkArt.Pose.PRAY,
	]
	for model in TownsfolkArt.MODELS:
		var column := 0
		for colour in TownsfolkArt.COLOURWAYS:
			_add(
				board,
				model * TownsfolkArt.COLOURWAYS + colour,
				column,
				model,
				TownsfolkArt.Pose.STAND,
				0,
				1.0
			)
			column += 1
		for k in poses.size():
			var load := k if k <= 3 else 0
			var facing := -1.0 if k % 2 == 1 else 1.0
			_add(
				board,
				model * TownsfolkArt.COLOURWAYS + k % TownsfolkArt.COLOURWAYS,
				column,
				model,
				poses[k],
				load,
				facing
			)
			column += 1
	root.add_child(board)


func _add(
	board: Board, variant: int, column: int, row: int, pose: int, load: int, facing: float
) -> void:
	var person := TownsfolkLayer.Walker.new()
	person.variant = variant
	person.load = load
	person.facing = facing
	person.step = 1.3
	person.clock = 0.4
	board.people.append(person)
	board.feet.append(Vector2(column * 30 + 15, row * 46 + 10))
	board.poses.append(pose)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 8:
		root.get_texture().get_image().save_png(_out)
		print("saved ", _out)
		return true
	return false
