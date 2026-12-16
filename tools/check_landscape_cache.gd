extends SceneTree
## Proves that the fortress's canvas (LandscapeLayer) redrawn only when masonry_key changes
## shows what a redraw on every tick shows. Two layers of the same Raven Keep siege, each in a
## viewport of its own: one as in the game, one forced to redraw the fortress on every tick.
## Their pictures are compared pixel by pixel on every tick; a difference means a painter of
## SiegeView.masonry_works reads a state the key misses (or a CanvasLoop lost its phase).
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/check_landscape_cache.gd \
##     [-- --skip=300 --ticks=900 --shots=/tmp/cache --save=res://tools/bench/saves/<save>.json]
## The gates of the bench's contact scenario open and close on the way. Exit code 1 on a
## difference.

const SAVE := "res://tools/bench/saves/raven_keep_day1.json"

const SIZE := Vector2i(1600, 900)
const GATE := SiegeCommand.Action

var _world: SimWorld
var _cached: LandscapeLayer
var _forced: LandscapeLayer
var _views: Array[SubViewport] = []
var _ticks: int = 900
var _frames: int = 0
var _checked: int = 0
var _different: int = 0
var _rebuilt: int = 0
var _drawn: int = 0
var _shots: String = ""
var _orders: Dictionary[int, Array] = {}


func _initialize() -> void:
	var skip := 300
	var save := SAVE
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--save="):
			save = arg.trim_prefix("--save=")
		if arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
		elif arg.begins_with("--skip="):
			skip = arg.trim_prefix("--skip=").to_int()
		elif arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(FileAccess.get_file_as_string(save), db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		printerr("cannot open ", save)
		quit(1)
		return
	_world = BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	for i in skip:
		_world.step()
	_plan_gates(skip)
	_cached = _layer()
	_forced = _layer()


## Both gates open, the grates drop and rise, the gates close: as the bench's contact run.
func _plan_gates(start: int) -> void:
	var fort := _world.siege.fortress
	var steps := {40: GATE.OPEN_GATE, 140: GATE.LOWER_GRATE, 260: GATE.RAISE_GRATE}
	steps[360] = GATE.CLOSE_GATE
	for gate in fort.gates:
		for after: int in steps:
			var action: SiegeCommand.Action = steps[after]
			var at := start + after + gate.index % 2
			var due: Array = _orders.get(at, [])
			due.append(SiegeCommand.create(at, action, gate.index))
			_orders[at] = due


func _layer() -> LandscapeLayer:
	var view := SubViewport.new()
	view.size = SIZE
	view.transparent_bg = false
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var frame := Node2D.new()
	var field := BattleSpace.PROJECTION * _world.siege.fortress.bounds.grow(500.0)
	field = field.grow_individual(0.0, 260.0, 0.0, 0.0)
	var fit := minf(SIZE.x / field.size.x, SIZE.y / field.size.y)
	frame.scale = Vector2(fit, fit)
	frame.position = -field.position * fit
	var layer := LandscapeLayer.new()
	frame.add_child(layer)
	view.add_child(frame)
	root.add_child(view)
	_views.append(view)
	return layer


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames > 2:
		_compare()
	if _frames > _ticks:
		print(
			(
				"%d ticks compared, the fortress redrawn on %d of them; %d differ"
				% [_checked, _rebuilt, _different]
			)
		)
		quit(1 if _different > 0 or _checked == 0 else 0)
		return true
	for command: SiegeCommand in _orders.get(_world.tick + 1, []):
		_world.queue_command(command)
	_rebuilt += int(_cached.redraws != _drawn)
	_drawn = _cached.redraws
	_world.step()
	var camera := Rect2(Vector2.ZERO, Vector2(SIZE))
	_cached.render(_world, camera, Vector2i(0, 1))
	_forced.render(_world, camera, Vector2i(0, 1))
	_forced.queue_redraw()
	return false


## The pictures of the last frame (both layers drew the same tick).
func _compare() -> void:
	var cached := _views[0].get_texture().get_image()
	var forced := _views[1].get_texture().get_image()
	if cached == null or forced == null:
		return
	_checked += 1
	if cached.get_data() == forced.get_data():
		return
	var differ := 0
	for y in range(0, SIZE.y, 2):
		for x in range(0, SIZE.x, 2):
			if not cached.get_pixel(x, y).is_equal_approx(forced.get_pixel(x, y)):
				differ += 1
	if differ == 0:
		return
	_different += 1
	print("tick %d: %d pixels differ" % [_world.tick, differ])
	if not _shots.is_empty():
		DirAccess.make_dir_recursive_absolute(_shots)
		cached.save_png(_shots.path_join("%d_cached.png" % _world.tick))
		forced.save_png(_shots.path_join("%d_forced.png" % _world.tick))
