extends SceneTree
## How many draw calls the landscape (LandscapeLayer) of a Raven Keep siege costs a frame, and
## how many each of its parts adds: the frame is drawn with the part hidden, and the drop is
## its share (a part between two others can also join or split their batches). The renderer
## starts a new draw call wherever the texture or the kind of primitive changes, so a sprite
## drawn between two others of another atlas costs two calls, not one.
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/landscape_draw_calls.gd \
##     [-- --bare]
## --bare: the walls without their growth (WallGrowth look 0).

const SAVE := "res://tools/bench/saves/raven_keep_day1.json"
## Frames a part is hidden for; the first ones settle the redraw.
const FRAMES: int = 12

var _world: SimWorld
var _layer: LandscapeLayer
var _frames: int = 0
var _plan: Array[String] = []
var _stage: int = -1
var _calls: int = 0
var _counted: int = 0
var _all: float = 0.0


func _initialize() -> void:
	if OS.get_cmdline_user_args().has("--bare"):
		WallGrowth.forced = 0
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(FileAccess.get_file_as_string(SAVE), db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		printerr("cannot open ", SAVE)
		quit(1)
		return
	_world = BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	for i in 900:
		_world.step()
	var frame := Node2D.new()
	var field := BattleSpace.PROJECTION * _world.siege.fortress.bounds.grow(100.0)
	var fit := minf(1600 / field.size.x, 900 / field.size.y)
	frame.scale = Vector2(fit, fit)
	frame.position = -field.position * fit
	_layer = LandscapeLayer.new()
	frame.add_child(_layer)
	root.add_child(frame)


func _process(_delta: float) -> bool:
	_frames += 1
	_layer.render(_world, Rect2(0, 0, 1600, 900), Vector2i(0, 1))
	if _frames == FRAMES:
		_plan = ["", "ground", "live", "town", "labels", "fortress"]
		for chunk in _layer._chunks:
			if not _kind(chunk) in _plan:
				_plan.append(_kind(chunk))
		_stage = 0
		return false
	if _stage < 0:
		return false
	var local := (_frames - FRAMES) % FRAMES
	if local > 3:
		_calls += int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_counted += 1
	if local < FRAMES - 1:
		return false
	var calls := float(_calls) / _counted
	_calls = 0
	_counted = 0
	if _stage == 0:
		_all = calls
		print("the landscape: %.1f draw calls a frame" % calls)
	else:
		print("  %-18s %6.1f" % [_plan[_stage], _all - calls])
	_stage += 1
	if _stage >= _plan.size():
		return true
	_hide(_plan[_stage])
	return false


## The kind of a fortress step ("wall 3" is a "wall").
func _kind(chunk: LandscapeLayer.Chunk) -> String:
	return chunk.step.name.rstrip("0123456789").strip_edges()


func _hide(part: String) -> void:
	for child in _layer.get_children():
		var item := child as CanvasItem
		var chunk := child as LandscapeLayer.Chunk
		item.visible = chunk == null or (part != "fortress" and _kind(chunk) != part)
	_layer._ground.visible = part != "ground"
	_layer._live.visible = part != "live"
	_layer._live_ground.visible = part != "live"
	_layer.town.visible = part != "town"
	_layer._labels.visible = part != "labels"
