extends SceneTree
## What the landscape costs on Raven Keep, on the CPU (building the canvas commands; the GPU
## is not timed): the old way, the whole scene on every tick, against the new one, the ground
## and the moving works on every tick and the fortress only when LandscapeLayer.masonry_key
## changes (recording its loops), or only its steps whose key changed (FortressChunks, one
## canvas each). Also how often that key changed while the siege ran, and (--parts) where a
## whole redraw goes. Run it with a real renderer, since the headless one drops
## the polygon work:
##   xvfb-run -a godot --path . --rendering-driver opengl3 -s res://tools/profile_landscape.gd \
##     [-- --skip=300 --ticks=600 --parts]

const SAVE := "res://tools/bench/saves/raven_keep_day1.json"


class Probe:
	extends Node2D
	var world: SimWorld
	var plots: Array[CitadelBuildings.Plot] = []
	var parts: bool = false
	## The steps' keys at the last draw, by name, and how many steps were redrawn.
	var keys: Dictionary[String, int] = {}
	var redrawn: int = 0
	var kinds: Dictionary[String, int] = {}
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
		var light := BattleLight.at(world.front)
		var steps := FortressChunks.steps(world, palette, false, light, plots, 0, false)
		_lap("chunks: the steps and their keys")
		CanvasLoop.begin(world.tick)
		for step in steps:
			if keys.get(step.name, 0) != step.key or keys.is_empty():
				step.paint.call(self, world.tick)
				redrawn += 1
				var kind := step.name.rstrip("0123456789").strip_edges()
				kinds[kind] = kinds.get(kind, 0) + 1
		CanvasLoop.end()
		_lap("chunks: changed steps recorded")
		var fresh: Dictionary[String, int] = {}
		for step in steps:
			fresh[step.name] = step.key
		keys = fresh
		if parts:
			_parts(steps)

	## Each step drawn alone, summed by its kind ("wall 3" counts as "wall").
	func _parts(steps: Array[FortressChunks.Step]) -> void:
		for step in steps:
			step.paint.call(self, world.tick)
			var kind := step.name.rstrip("0123456789").strip_edges()
			_lap("part: %s (x%d)" % [kind, _count(steps, kind)])

	func _count(steps: Array[FortressChunks.Step], kind: String) -> int:
		var count := 0
		for step in steps:
			count += int(step.name.rstrip("0123456789").strip_edges() == kind)
		return count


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
	var changed := _probe.times["chunks: changed steps recorded"]
	changed += _probe.times["chunks: the steps and their keys"] * _changes / float(_ticks)
	print(
		(
			"per tick with a canvas per step: %.3f ms (%d steps redrawn in %d ticks)"
			% [(live + changed) / 1000.0 / _frames, _probe.redrawn, _frames]
		)
	)
	print("steps redrawn, by kind (the first drawing included): ", _probe.kinds)
	return true
