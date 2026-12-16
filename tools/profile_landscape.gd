extends SceneTree
## What the landscape costs on Raven Keep, on the CPU (building the canvas commands; the GPU
## is not timed): the old way, the whole scene on every tick, against the new one, the ground
## and the moving works on every tick and the fortress only when LandscapeLayer.masonry_key
## changes (recording its loops). Also how often that key changed while the siege ran, and
## (--parts) where a whole redraw goes. Run it with a real renderer, since the headless one drops
## the polygon work:
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/profile_landscape.gd \
##     [-- --skip=300 --ticks=600 --parts]

const SAVE := "res://tools/bench/saves/raven_keep_day1.json"


class Probe:
	extends Node2D
	var world: SimWorld
	var plots: Array[CitadelBuildings.Plot] = []
	var parts: bool = false
	var times: Dictionary[String, int] = {}
	var _t: int = 0

	func _lap(part: String) -> void:
		var now := Time.get_ticks_usec()
		times[part] = times.get(part, 0) + now - _t
		_t = now

	func _draw() -> void:
		var palette := Vector2i.ZERO
		_t = Time.get_ticks_usec()
		BattleLandscape.paint_scene(self, Rect2(), world, palette, plots, 0)
		_lap("old: whole scene, every tick")
		BattleLandscape.paint_ground(self, Rect2(), world)
		BattleLandscape.paint_live(self, world)
		_lap("new: ground + live, every tick")
		CanvasLoop.begin(world.tick)
		BattleLandscape.paint_masonry(self, world, palette, plots, 0)
		CanvasLoop.end()
		_lap("new: fortress recorded, on a change")
		if parts:
			_parts(palette)

	func _parts(palette: Vector2i) -> void:
		var siege := world.siege
		var light := BattleLight.at(world.front)
		var wall := siege.fortress
		var look := WallGrowth.look_of(world)
		var tick := world.tick
		CitadelCourt.paint(self, world, palette.x, light)
		_lap("part: court")
		StonewatchStructures.rampart_shadows(self, wall, light)
		for tower: SiegeTower in siege.towers.values():
			var foot := MarchFortress.tower_foot(siege, tower.site)
			TowerArt.cast(self, foot, tower, light, TowerArt.module_width(siege, tower))
		_lap("part: shadows")
		if wall.ring != null:
			SiegeView._ring_sections(self, siege, false, tick, palette, light, 0, look)
			SiegeView._ring_sections(self, siege, true, tick, palette, light, 0, look)
		_lap("part: ring sections")
		for section in wall.segments:
			SiegeView._wall(self, siege, section, tick, palette, light, 0, look)
		_lap("part: curtain walls")
		SiegeView.live_works(self, world, light)
		_lap("part: live works")


var _world: SimWorld
var _layer: LandscapeLayer
var _probe: Probe
var _frames: int = 0
var _ticks: int = 600
var _changes: int = 0
var _last_key: int = 0


func _initialize() -> void:
	var skip := 300
	var parts := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
		elif arg.begins_with("--skip="):
			skip = arg.trim_prefix("--skip=").to_int()
		parts = parts or arg == "--parts"
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryCodec.decode(FileAccess.get_file_as_string(SAVE), db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		printerr("cannot open ", SAVE)
		quit(1)
		return
	_world = BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	for i in skip:
		_world.step()
	_layer = LandscapeLayer.new()
	root.add_child(_layer)
	_probe = Probe.new()
	_probe.world = _world
	_probe.parts = parts
	root.add_child(_probe)
	_last_key = LandscapeLayer.masonry_key(_world)


func _process(_delta: float) -> bool:
	_frames += 1
	_world.step()
	var key := LandscapeLayer.masonry_key(_world)
	_changes += int(key != _last_key)
	_last_key = key
	_layer.render(_world, Rect2(-2000, -2000, 6000, 4000), Vector2i.ZERO)
	_probe.plots = _layer.plots
	_probe.queue_redraw()
	if _frames < _ticks:
		return false
	print(
		(
			"Raven Keep ticks %d..%d: the fortress's key changed on %d ticks (%.1f%%)"
			% [_world.tick - _ticks, _world.tick, _changes, 100.0 * _changes / _ticks]
		)
	)
	for part: String in _probe.times:
		print("%-38s %7.3f ms" % [part, _probe.times[part] / 1000.0 / _frames])
	var old := _probe.times["old: whole scene, every tick"]
	var live := _probe.times["new: ground + live, every tick"]
	var fortress := _probe.times["new: fortress recorded, on a change"]
	var now := live + fortress * _changes / float(_ticks)
	print("per tick: old %.3f ms, new %.3f ms" % [old / 1000.0 / _frames, now / 1000.0 / _frames])
	return true
