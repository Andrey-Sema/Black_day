extends SceneTree
## Runs the siege display's test scene (scenes/dev/siege_display_stage.tscn) for a while and
## saves a screenshot plus its counters, e.g.:
##   xvfb-run -a godot --path . --rendering-driver opengl3 \
##     -s res://tools/siege_display/stage_shot.gd -- --out=/tmp/stage.png [--ridge]
## By default the scene runs its stand-in owner (SiegeTestSource); with --ridge it runs the
## real native owner on the Ridge assault (tests/sim/test_session_campaign.gd) through
## SiegePublication. Either way three ticks per frame, the scene's frame loop stepping it.

const Scenario = preload("res://tests/sim/test_session_campaign.gd")
const GEN: int = 9001

var _stage: SiegeDisplayStage
var _frames: int = 0
var _last: int = 22
var _out: String = "user://siege_display_stage.png"


func _initialize() -> void:
	var ridge := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		ridge = ridge or arg == "--ridge"
	_stage = (load("res://scenes/dev/siege_display_stage.tscn") as PackedScene).instantiate()
	_stage.ticks_per_frame = 3
	if ridge and not _ridge():
		quit(1)
		return
	root.add_child(_stage)


## The real owner's Ridge assault in the scene, before its _ready (which would start the
## stand-in battle otherwise).
func _ridge() -> bool:
	var fixture := Scenario.new()
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var w := fixture._ridge(db, 71, true)
	var owner := SiegeSession.start_expedition(w, GEN)
	var feed := null if owner == null else SiegeDisplayFeed.attach(owner, w, _stage.display)
	if feed == null or not _stage.start_battle(owner, feed):
		print("STAGE no native owner")
		return false
	_stage.queue_commands(fixture._orders(w))
	_last = 400  # past the breach (tick 888 at seed 71)
	return true


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < _last:
		return false
	var stats := _stage.display.stats()
	print(
		(
			(
				"STAGE tick %d, messages %d, effects %d, sounds %d (waiting %d), lines %d, "
				+ "acknowledged %d, repeated %d, backpressure %d"
			)
			% [
				_stage.shown_tick(),
				_stage.history.size(),
				_stage.effect_log.size(),
				_stage.sound_log.size(),
				_stage.sounds_waiting(),
				_stage.lines.size(),
				_stage.feed.acknowledged,
				stats[&"repeated_events"],
				stats[&"backpressure"]
			]
		)
	)
	var image := root.get_texture().get_image()
	if image != null:
		image.save_png(_out)
		print("STAGE shot ", _out)
	return true
