class_name BattleReview
extends RefCounted
## Local post-battle statistics and reproducible diagnostics.

const Proof = preload("res://src/core/siege_proof.gd")
const PATH: String = "user://battle-history.jsonl"
const MAX_HISTORY: int = 250 * 1024

var notice: String = ""
var validated_tick: int = 0
var logged: bool = false
var reported: bool = false
## Re-play finished battles on a worker thread (false: at once, for tests and tools).
var background: bool = true
## Campaign battles whose re-play disagreed since the owner last looked (it then marks the
## campaign unverified and sets this back to 0).
var forged: int = 0
## Finished battles being re-played (BattleWitness) before they earn achievements and records.
var witnesses: Array[BattleWitness] = []
var frame_history: FrameHistory
var _db: GameDB
var _records: RecordBook


func _init(db: GameDB = null) -> void:
	_db = db
	# The battle screen's review (the one given the database) tells about a crashed last session.
	if db != null and Log.take_previous_crash():
		notice = "The last session ended unexpectedly: press Report bug to send its logs"


func reset() -> void:
	validated_tick = 0
	logged = false
	reported = false


## [param trusted] is false while the campaign behind this battle is unverified: such battles
## earn no achievements and set no records.
func update(
	runner: SimRunner,
	replay: Replay,
	options: GameOptions,
	active: bool,
	trusted: bool = true,
	records: RecordBook = null
) -> void:
	var world := runner.world
	if records != null:
		_records = records
	settle()
	for message in runner.drain_diagnostics():
		Log.info("sim", message)
	if OS.is_debug_build() and not reported and world.tick - validated_tick >= SimWorld.TICK_RATE:
		validated_tick = world.tick
		var problems := world.validate()
		if not problems.is_empty():
			reported = true
			Log.error("sim", "invariants broken: " + " · ".join(problems.slice(0, 5)))
			report(world, replay, options, problems)
	if not active or logged or world.get_winner() == SimWorld.NO_WINNER:
		return
	logged = true
	_record(world, replay)
	if not trusted:
		return  # an unverified campaign earns nothing: nothing to check
	if _db == null:
		_db = GameDB.load_default(SimWorld.TICK_RATE)
	var witness := BattleWitness.new(_db, replay, world)
	witness.campaign = replay.setup.has("campaign")
	if witness.verdict == BattleWitness.Verdict.UNCHECKED:
		Log.info("integrity", "battle too long to re-play (%d ticks): taken as is" % world.tick)
		_award(world, replay)
		return
	witness.start(background)
	witnesses.append(witness)
	settle()


## Hands out what the battles whose re-play is done have earned: achievements and records
## for the honest ones, nothing for the forged ones (and their campaign turns unverified).
func settle() -> void:
	var waiting: Array[BattleWitness] = []
	for witness in witnesses:
		if not witness.done():
			waiting.append(witness)
		elif witness.verdict == BattleWitness.Verdict.HONEST:
			_award(witness.world, witness.replay)
		elif witness.verdict == BattleWitness.Verdict.FORGED:
			Log.warn(
				"integrity",
				(
					"battle re-play disagrees at tick %d (checksum %s, winner %d): no awards"
					% [witness.tick, witness.checksum, witness.winner]
				)
			)
			if witness.campaign:
				forged += 1
	witnesses = waiting


## Stops the re-plays still running (the battle scene is closing).
func cancel() -> void:
	for witness in witnesses:
		witness.cancel()
	witnesses.clear()


func _award(world: SimWorld, replay: Replay) -> void:
	if not Integrity.is_clean():
		return  # a cheat tool showed up while the re-play ran
	PlatformProgress.record_battle(world, replay, true)
	if _records != null and world.commander != null and world.commander.endless:
		_records.submit_endless(world.commander.waves, replay)


## Saves a bug report and returns its path ("" on failure). Where sending is set up
## (autoload Reports), the caller offers to send it; otherwise Android copies it to Downloads.
func report(
	world: SimWorld,
	replay: Replay,
	options: GameOptions,
	issues: PackedStringArray,
	manual: Dictionary = {}
) -> String:
	var now := Time.get_ticks_usec()
	var performance := {} if frame_history == null else frame_history.snapshot(now)
	performance["memory"] = MemorySnapshot.capture()
	performance["tick_rate"] = SimWorld.TICK_RATE
	if DisplayServer.get_name() != "headless":
		var size := DisplayServer.window_get_size()
		var hz := DisplayServer.screen_get_refresh_rate(DisplayServer.window_get_current_screen())
		performance["display"] = {
			"width": size.x,
			"height": size.y,
			"refresh_hz": hz if is_finite(hz) and hz > 0 else null,
			"vsync_mode": DisplayServer.window_get_vsync_mode(),
			"frame_ceiling": Engine.max_fps,
			"renderer": RenderingServer.get_current_rendering_method(),
			"gpu": RenderingServer.get_video_adapter_name(),
			"debug_build": OS.is_debug_build(),
			"native_separation": world.native != null,
			"native_soldiers": world.soldier_batch != null,
			"ground_detail": options.ground_detail(),
		}
	if OS.has_feature("android"):
		performance["android"] = android_performance(options, world.native != null)
	if frame_history != null:
		var route := frame_history.route.report()
		if not route.is_empty():
			route["timing"] = timing(performance)
			performance["simulation"] = route
	if not manual.is_empty():
		performance["f9_flight"] = manual["flight"]
	var pane := (
		{"reason": "no_frame_history"} if frame_history == null else frame_history.ab_window(now)
	)
	performance["f9_comparison"] = F9Comparison.capture(replay, options, performance, pane)
	var saved := BugReport.save(
		replay, world.tick, issues, Log.log_path, options.snapshot(), performance, manual
	)
	notice = "Report saved in user data" if not saved.is_empty() else "Could not save report"
	if not saved.is_empty():
		Log.info("report", "bug report saved: " + ProjectSettings.globalize_path(saved))
		if not Reports.is_configured() and not BugReport.share_copy(saved).is_empty():
			notice = "Report saved in Downloads/Black Day"
	return saved


## Capture once, with the report, not in the frame loop. The engine FPS ceiling and
## reported display refresh rate do not measure frames actually presented by Android.
static func android_performance(options: GameOptions, native_separation: bool) -> Dictionary:
	var display := DisplayServer.get_name()
	var drawn := display != "headless"
	var hz := (
		DisplayServer.screen_get_refresh_rate(DisplayServer.window_get_current_screen())
		if drawn
		else -1.0
	)
	return {
		"device_model": OS.get_model_name(),
		"system_version": OS.get_version(),
		"engine_version": str(Engine.get_version_info().get("string", "")),
		"display_server": display,
		"renderer": RenderingServer.get_current_rendering_method(),
		"rendering_driver": RenderingServer.get_current_rendering_driver_name() if drawn else "",
		"gpu": RenderingServer.get_video_adapter_name() if drawn else "",
		"gpu_vendor": RenderingServer.get_video_adapter_vendor() if drawn else "",
		"gpu_api": RenderingServer.get_video_adapter_api_version() if drawn else "",
		"display_hz": hz if is_finite(hz) and hz > 0 else null,
		"frame_ceiling": Engine.max_fps,
		"configured_frame_ceiling": GameOptions.ANDROID_FRAME_LIMITS[options.android_frame_limit],
		"ground_detail": options.ground_detail_for(true),
		"debug_build": OS.is_debug_build(),
		"native_separation": native_separation,
	}


## Simulation, hand-over to Godot and frame kept apart: a faster tick is not more FPS.
## The ticks and the hand-over run on a worker; they cost a frame only when it had to be
## held for them (frames_held_for_simulation), otherwise the frame is drawing or waiting.
static func timing(performance: Dictionary) -> Dictionary:
	var held := 0
	var samples: Array = performance.get("samples", [])
	for row: Variant in samples:
		if row is Dictionary:
			held += DataConvert.to_int((row as Dictionary).get("held_frames", 0))
	var out := {"frames_held_for_simulation": held}
	for pair: Array in [
		["simulation_ms_per_tick", "sim_tick_ms"],
		["simulation_max_tick_ms", "tick_max_ms"],
		["ticks_per_second", "ticks_per_second"],
		["handover_ms_per_job", "handover_ms"],
		["handover_max_ms", "handover_max_ms"],
		["frame_ms", "frame_mean_ms"],
		["fps", "average_fps"],
		["render_cpu_ms", "render_cpu_ms"],
		["render_gpu_ms", "render_gpu_ms"],
	]:
		if performance.has(pair[1]):
			out[pair[0]] = performance[pair[1]]
	return out


static func _record(world: SimWorld, replay: Replay) -> void:
	var stage: Dictionary = replay.setup.get("campaign", {})
	var record := {
		"schema": 1,
		"seed": world.rng_seed,
		"replay_setup": replay.setup_id,
		"mission": stage.get("mission", ""),
		"day": stage.get("day", 1),
		"winner": world.get_winner(),
		"ticks": world.tick,
		"oaths": replay.setup.get("oaths", 0),
		"difficulty": replay.setup.get("commander", 0),
		"blue": world.alive_count(0),
		"red": world.alive_count(1),
		"checksum": Proof.claim(world),
		"lineup": _lineup(stage),
	}
	if world.commander != null:
		record["waves"] = world.commander.waves
	var file: FileAccess
	if FileAccess.file_exists(PATH):
		file = FileAccess.open(PATH, FileAccess.READ_WRITE)
		if file != null and file.get_length() > MAX_HISTORY:
			file.close()
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(PATH),
				ProjectSettings.globalize_path(PATH + ".previous")
			)
			file = FileAccess.open(PATH, FileAccess.WRITE)
	else:
		file = FileAccess.open(PATH, FileAccess.WRITE)
	if file != null:
		file.seek_end()
		file.store_line(JSON.stringify(record))
	Log.info(
		"battle",
		"seed %d finished at tick %d, winner %d" % [world.rng_seed, world.tick, world.get_winner()]
	)


static func _lineup(stage: Dictionary) -> Dictionary:
	var counts := {}
	var roster: Array = stage.get("roster", [])
	for row: Dictionary in roster:
		var id := str(row.get("kind", ""))
		counts[id] = DataConvert.to_int(counts.get(id)) + DataConvert.to_int(row.get("fit"))
	return counts
