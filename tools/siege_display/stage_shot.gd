extends SceneTree
## Runs the display adapter's test scene (scenes/dev/siege_display_stage.tscn) for a while
## and saves a screenshot plus its counters, e.g.:
##   xvfb-run -a godot --path . --rendering-driver opengl3 \
##     -s res://tools/siege_display/stage_shot.gd -- --out=/tmp/stage.png
## The scene runs the stand-in owner three ticks per frame.

var _stage: SiegeDisplayStage
var _frames: int = 0
var _out: String = "user://siege_display_stage.png"


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	_stage = (load("res://scenes/dev/siege_display_stage.tscn") as PackedScene).instantiate()
	_stage.ticks_per_frame = 3
	root.add_child(_stage)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 22:
		return false
	_stage.pump.wait()
	var stats := _stage.display.stats()
	print(
		(
			"STAGE tick %d, events %d, effects %d, sounds %d (waiting %d), lost %d, snapshots %d"
			% [
				_stage.shown_tick(),
				_stage.received.size(),
				_stage.effect_log.size(),
				_stage.sound_log.size(),
				_stage.sounds_waiting(),
				stats[&"lost_events"],
				_stage.pump.snapshots_read
			]
		)
	)
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png(_out)
		print("STAGE shot ", _out)
	return true
