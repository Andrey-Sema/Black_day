extends SceneTree
## Dev: frames of a real battle's soldiers and moving layer (marks, health bars, arrows, sparks,
## hero shields) at four camera spots, for a pixel A/B of a drawing change. The same command
## on two versions must give the same PNGs (the frames are repeatable: fixed fps, fixed seed).
##   xvfb-run -a godot --path . --rendering-driver opengl3 --audio-driver Dummy \
##       --resolution 1280x720 --fixed-fps 30 -s tools/moving_shot.gd -- --out=/tmp/moving \
##       --ticks=540
## Writes <out>_0.png .. <out>_3.png. An endless battle (seed 5) after --ticks: archers are
## shooting from about tick 350. Spots: the middle of the armies, then left, right and up,
## so that part of the battle is off screen.

const SPOTS: Array[Vector2] = [Vector2(0, 0), Vector2(-650, 0), Vector2(720, 150), Vector2(0, -330)]
const FRAMES_PER_SPOT: int = 4

var _out := "/tmp/moving"
var _ticks := 540
var _world: SimWorld
var _camera: BattleCamera
var _art: SoldierArt
var _feedback: BattleFeedback
var _ticker := FixedTicker.new(SimWorld.TICK_RATE)
var _selection := Selection.new(0)
var _frame := 0
var _shot := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	_world = BattleSetup.from_replay(db, BattleSetup.endless_replay(5, 1, 0))
	for i in _ticks:
		_world.step()
	_camera = BattleCamera.new()
	_camera.field = Rect2(-4000, -4000, 8000, 8000)
	_camera.zoom = Vector2.ONE * 0.8
	_art = SoldierArt.new()
	_feedback = BattleFeedback.new()
	_feedback.soldiers = _art
	root.add_child(_camera)
	root.add_child(_art)
	root.add_child(_feedback)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		_camera.make_current()
	var sum := Vector2.ZERO
	for unit in _world.units:
		sum += unit.pos
	var middle := BattleSpace.project(sum / maxf(_world.units.size(), 1.0))
	_camera.center_on(middle + SPOTS[_shot])
	_world.step()
	_feedback.events(_world.events, _camera)
	_art.render(_world, 0.5, _camera.visible_area())
	_feedback.update(_world, _selection, _ticker, _camera, 1.0 / 30.0)
	if _frame % FRAMES_PER_SPOT == 0:
		root.get_texture().get_image().save_png("%s_%d.png" % [_out, _shot])
		var snapshot := _feedback._snapshot
		print(
			(
				"moving_shot %d: %d arrows, %d sparks, %d hero shields"
				% [
					_shot,
					snapshot.arrow_count,
					_feedback._effects.size(),
					snapshot.shield_marks.size()
				]
			)
		)
		_shot += 1
		if _shot >= SPOTS.size():
			return true
	return false
