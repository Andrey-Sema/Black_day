class_name BenchRun
extends Node
## A benchmark run of the real game (docs/performance/WINDOWS_BENCH.md), started by
##   BlackDay.exe -- --bench=<scenario.json> --bench-out=<folder> [--bench-label=A]
##   [--bench-run=1] [--bench-commit=<sha>]
## It plays a copy of the scenario's story profile with optional replay orders: the
## morning, the battle (skipped fast to a tick, warmed up, then measured with the scenario's
## camera route), the rest of the battle played out fast, and the night and the next morning
## (each day change measured), writes BenchReport and quits.
##
## Only campaign actions and explicit replay commands are sent. The run
## refuses a user folder that holds a player's options or profiles: run it with its own
## user folder (APPDATA on Windows, XDG_DATA_HOME on Linux), as tools/bench/windows/run.ps1 does.

enum State { IDLE, OPENING, TO_BATTLE, SKIP, WARMUP, BATTLE, FINISH, SETTLE, DAWN, DONE }

## The profile name the copy is played under.
const PROFILE: String = "benchrun"
const StartupTrace = preload("res://src/core/bench/bench_startup_trace.gd")
const PHASE := CampaignState.Phase
## Files a player's user folder has and a fresh one does not (GameOptions, CampaignFile,
## BattleSave, SaveJournal, RecordBook), besides profiles and story battle saves.
const PLAYER_FILES: Array[String] = [
	"game-options.json",
	"siege-checkpoint.json",
	"battle-save.json",
	"save-journal.json",
	"records.json",
]
const MAX_DAY_CHANGES: int = 4

var config: BenchConfig
var state: State = State.IDLE
var segments: Array[BenchSegment] = []

var _session: BattleSession
var _report := BenchReport.new()
var _segment: BenchSegment
var _segment_start: int = 0
var _state_start: int = 0
var _begun: int = 0
var _requested: int = -1
var _switched: int = -1
var _phase_from: int = -1
var _home := Vector3.ZERO
var _homed: bool = false
var _held: bool = false
var _last_draw: int = -1
var _runner: SimRunner
var _jobs_seen: int = 0
var _dropped_seen: int = 0
var _world_seen: int = 0
var _probe_first: Dictionary = {}
## The battle window runs from this tick for config.measure_ticks() ticks.
var _battle_from: int = 0
var _day_changes: int = 0
var _raid: bool = false
var _qa_headless: bool = false
var _trace_deadline: int = 0
var _trace_first_draw: bool = false


## The run asked for on the command line, or null. Call before the story binds its profile.
static func create(session: BattleSession) -> BenchRun:
	var args := arguments(OS.get_cmdline_user_args())
	if not args.has("bench"):
		StartupTrace.mark("bench.flag_absent")
		return null
	StartupTrace.mark("bench.flag_present")
	var bench := BenchRun.new()
	bench.name = "BenchRun"
	bench.process_priority = -100  # before the battle scene's own _process
	bench._session = session
	bench._qa_headless = OS.get_cmdline_user_args().has("--bench-qa-headless")
	session.add_child(bench)
	var problem := bench._prepare(args)
	if not problem.is_empty():
		bench._fail(problem)
	else:
		bench._begin.call_deferred()
	return bench


## --bench-* options: {"bench": path, "bench-out": folder, ...}.
static func arguments(user_args: PackedStringArray) -> Dictionary:
	var found := {}
	for arg in user_args:
		if arg.begins_with("--bench") and arg.contains("="):
			var key := arg.substr(2, arg.find("=") - 2)
			found[key] = arg.substr(arg.find("=") + 1)
	return found


## Files in [param folder] that show it belongs to a player (empty for a fresh folder).
static func player_files(folder: String) -> PackedStringArray:
	var found := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file in PLAYER_FILES or file.begins_with("black-day-profile-"):
			found.append(file)
		elif file.begins_with("battle-save-story-"):
			found.append(file)
	return found


func _prepare(args: Dictionary) -> String:
	_report.folder = str(args.get("bench-out", "user://bench"))
	_report.label = str(args.get("bench-label", "A")).validate_filename()
	_report.run = maxi(1, str(args.get("bench-run", "1")).to_int())
	if _qa_headless and DisplayServer.get_name() != "headless":
		return "--bench-qa-headless requires the headless display server"
	if not _qa_headless:
		StartupTrace.mark("bench.machine_metadata")
		_report.meta = _machine(args)
		StartupTrace.mark("bench.machine_ready")
	var problem := _load_scenario(str(args.get("bench")))
	if problem.is_empty():
		StartupTrace.mark("bench.profile_guard")
		var owned := player_files("user://")
		StartupTrace.mark("bench.profile_guard_returned")
		if not owned.is_empty():
			problem = (
				"the user folder %s is not a fresh one (%s): run with its own folder"
				% [OS.get_user_data_dir(), ", ".join(owned)]
			)
	if problem.is_empty():
		problem = _copy_save()
	if problem.is_empty():
		StartupTrace.mark("bench.options_apply")
		_override_options()
		StartupTrace.mark("bench.prepare_done")
	return problem


func _load_scenario(path: String) -> String:
	StartupTrace.mark("bench.scenario_read")
	var text := FileAccess.get_file_as_string(path)
	StartupTrace.mark("bench.scenario_read_returned")
	if text.is_empty():
		return "cannot read scenario %s" % path
	config = BenchConfig.parse(text, path.get_base_dir())
	StartupTrace.mark("bench.scenario_parsed")
	if not config.is_valid():
		return "scenario: " + "; ".join(config.errors)
	if not config.journal.commands.is_empty():
		_report.meta["journal_sha256"] = config.journal.digest
		_report.meta["battle_seed"] = config.journal.seed
	_report.meta["scenario"] = config.name
	_report.meta["scenario_sha256"] = text.sha256_text()
	return ""


## Plays a copy of the save under its own profile name: the file itself is only read.
func _copy_save() -> String:
	StartupTrace.mark("bench.save_read")
	var text := FileAccess.get_file_as_string(config.save_path)
	StartupTrace.mark("bench.save_read_returned")
	if text.is_empty():
		return "cannot read save %s" % config.save_path
	_report.meta["save_sha256"] = text.sha256_text()
	StartupTrace.mark("bench.save_decode")
	var profile := StoryCodec.decode(text, _session.db)
	StartupTrace.mark("bench.save_decoded")
	if profile == null:
		return "this build cannot read the save (another profile format?)"
	if profile.battle == null or profile.battle.phase != PHASE.MORNING:
		return "the save must stand at a story morning before a battle"
	profile.name = PROFILE
	var encoded := StoryCodec.encode(profile)
	StartupTrace.mark("bench.save_journal_write")
	var error := SaveJournal.write(StoryFlow.DIRECTORY % PROFILE, encoded)
	StartupTrace.mark("bench.save_journal_result_%s" % error)
	return "" if error == OK else "cannot copy the save (%s)" % error_string(error)


## The same options in every build and on every machine; never saved.
func _override_options() -> void:
	var options := _session._hud.options
	options.story_profile = PROFILE
	options.window_mode = GameOptions.WindowMode.WINDOWED
	options.confine_cursor = false
	options.frame_limit = GameOptions.FRAME_LIMITS.find(-1)  # unlimited, V-Sync off
	options.desktop_ground_detail = config.ground_detail
	options.talk_intensity = config.talk_intensity
	options.interface_scale = config.interface_scale
	options.language = config.language
	options.battle_hints = false
	options.tutorial_done = true
	options.show_fps = false
	TranslationServer.set_locale(config.language)


func _begin() -> void:
	StartupTrace.mark("bench.begin")
	_begun = Time.get_ticks_usec()
	if not _qa_headless:
		var window := get_window()
		if config.fullscreen:
			window.mode = Window.MODE_FULLSCREEN
		else:
			window.mode = Window.MODE_WINDOWED
			window.size = config.window
		if config.trace:
			var late: Node = preload("res://src/core/bench/bench_late_mark.gd").new()
			late.name = "BenchLateMark"
			_session.add_child(late)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		RenderingServer.frame_post_draw.connect(_on_post_draw)
	StartupTrace.mark("bench.continue")
	_session._hud.menu.choose(&"continue")
	_enter(State.OPENING)
	_open(BenchSegment.OTHER, "opening", 1.0)


## Only scripted inputs reach the battle.
func _input(_event: InputEvent) -> void:
	if state != State.IDLE and state != State.DONE:
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if state in [State.IDLE, State.DONE]:
		return
	var now := Time.get_ticks_usec()
	if now - _begun > config.max_s * 1_000_000.0:
		_fail("the run took longer than max_s")
		return
	var runner := _session.runner
	_held = runner == null or not runner.is_ready()
	_trace_progress(runner, now)
	if not _held:
		if not _qa_headless:
			_observe(runner)
		_advance(now)
	if state == State.DONE:
		return
	_place_camera(now)
	# The scene normally starts ticks from frame_pre_draw. Headless QA has
	# process frames but may never receive that signal. Start only here,
	# after reads, before the scene's own _process (priority -100).
	if _qa_headless and _session.runner != null:
		_session.runner.start_due(tick_dispatch_limit())


## Neither A nor B may batch across a measured boundary when rendering is slow.
func tick_dispatch_limit() -> int:
	if state not in [State.TO_BATTLE, State.SKIP] or config.journal.commands.is_empty():
		return _phase_limit()
	return _journal_limit()


func _journal_limit() -> int:
	var journal := config.journal
	# The campaign can open the world after BenchRun._process but before
	# this frame's draw. Hold tick zero until the journal is armed.
	if state == State.TO_BATTLE:
		return 0
	if state == State.SKIP and not _session.runner.is_running():
		var error := journal.submit(_session.runner, _session.replay)
		if not error.is_empty():
			_fail(error)
			return 0
		return journal.limit(config.skip_to_tick)
	return _phase_limit()


func _phase_limit() -> int:
	match state:
		State.SKIP:
			return config.skip_to_tick
		State.WARMUP:
			return _battle_from
		State.BATTLE:
			return _battle_from + config.measure_ticks()
	return -1


func _trace_progress(runner: SimRunner, now: int) -> void:
	if not StartupTrace.enabled() or now < _trace_deadline:
		return
	_trace_deadline = now + 5_000_000
	var tick := -1 if _held else runner.world.tick
	var backlog := 0 if runner == null else runner.backlog()
	StartupTrace.mark("bench.progress_%s tick=%d backlog=%d" % [State.keys()[state], tick, backlog])


## Frame intervals: from one finished drawing to the next.
func _on_post_draw() -> void:
	if not _trace_first_draw:
		_trace_first_draw = true
		StartupTrace.mark("bench.first_post_draw")
	var now := Time.get_ticks_usec()
	if _last_draw >= 0 and _segment != null:
		_segment.add_frame(now - _last_draw, _held)
	_last_draw = now


## The finished job's step times and the ticks dropped since the last frame.
func _observe(runner: SimRunner) -> void:
	if runner != _runner:
		_runner = runner
		_jobs_seen = 0
		_dropped_seen = runner.dropped_ticks + _session.ticker.dropped_ticks
	if _segment == null:
		return
	if runner.jobs > _jobs_seen:
		_jobs_seen = runner.jobs
		_segment.add_ticks(runner.last_ticks_usec)
	var dropped := runner.dropped_ticks + _session.ticker.dropped_ticks
	_segment.dropped_ticks += maxi(0, dropped - _dropped_seen)
	_dropped_seen = dropped
	var world := _session.world
	if world.get_instance_id() != _world_seen:
		_world_seen = world.get_instance_id()
		_segment.worlds += 1
	if _segment.start_tick < 0:
		_segment.start_tick = world.tick
	_segment.end_tick = world.tick


func _advance(now: int) -> void:
	var campaign := _session._campaign.state
	var story_open := _session._story.open
	var waited := (now - _state_start) / 1_000_000.0
	var world := _session.world
	match state:
		State.OPENING:
			if story_open or campaign == null or campaign.story_id.is_empty():
				if waited > config.switch_max_s:
					_fail("the save did not open")
				return
			if campaign.phase != PHASE.MORNING:
				_fail("the save opened at %s, not a morning" % _phase_name(campaign.phase))
				return
			StartupTrace.mark("bench.story_morning_loaded")
			_home = Vector3(_session._camera.position.x, _session._camera.position.y, 0.0)
			_homed = true
			_request_advance(BenchSegment.CHANGE, "morning_to_battle", now)
			_enter(State.TO_BATTLE)
		State.TO_BATTLE:
			if _switch_seen(campaign, now):
				_close()
				_battle_or_skip(world)
			elif waited > config.switch_max_s:
				_fail("the battle did not start")
		State.SKIP:
			if world.tick >= config.skip_to_tick or _battle_over(world, campaign):
				_start_warmup()
		State.WARMUP:
			if world.tick >= _battle_from or _battle_over(world, campaign):
				_start_battle(world)
		State.BATTLE:
			var over := _battle_over(world, campaign)
			if over or world.tick >= _battle_from + config.measure_ticks():
				_end_battle(world, over)
			elif waited > config.finish_max_s:
				_fail("the battle window did not end within finish.max_s")
		State.FINISH:
			if _battle_over(world, campaign):
				_settle(now)
			elif waited > config.finish_max_s:
				_fail("the battle did not end within finish.max_s")
		State.SETTLE:
			_wait_night(campaign, story_open, now)
		State.DAWN:
			_wait_dawn(campaign, story_open, now)


func _battle_or_skip(world: SimWorld) -> void:
	if world.tick < config.skip_to_tick:
		_enter(State.SKIP, config.skip_speed)
		_open(BenchSegment.OTHER, "skip", config.skip_speed)
	else:
		_start_warmup()


## Window bounds are ticks, not seconds: both builds measure the same part of the battle even
## when one of them falls behind the clock.
func _start_warmup() -> void:
	if not config.journal.commands.is_empty():
		if config.journal.cursor != config.journal.commands.size():
			_fail("incomplete command journal")
			return
		_report.meta["journal_orders"] = config.journal.cursor
	_battle_from = maxi(config.skip_to_tick, _session.world.tick) + config.warmup_ticks()
	_enter(State.WARMUP, config.battle_speed)
	_open(BenchSegment.OTHER, "warmup", config.battle_speed)


func _start_battle(world: SimWorld) -> void:
	_enter(State.BATTLE, config.battle_speed)
	_open(BenchSegment.BATTLE, "battle", config.battle_speed)
	_segment.start_tick = world.tick
	_segment.notes["unix_start"] = snappedf(Time.get_unix_time_from_system(), 0.001)
	var history := _session._review.frame_history
	if config.trace and history != null:
		DrawProbe.enabled = true
		DrawProbe.take()
		history.trace_rows.clear()
		history.tracing = true
	_segment.notes["checksum"] = str(world.checksum())
	_probe_first = SimPathProbe.sample(world)


func _end_battle(world: SimWorld, over: bool) -> void:
	var route := SimPathProbe.verdict(_probe_first, SimPathProbe.sample(world))
	_segment.notes.merge(route)
	if _qa_headless:
		var proof := "%s %s ticks" % [route.sim_path, route.sim_cpp_ticks]
		print("BENCH_QA_WINDOW %s" % proof)
		StartupTrace.mark("bench.qa_window " + proof)
		var require_native := _session.experimental_assault or _session.experimental_defense
		var exact: bool = route.sim_path == "cpp" and route.sim_cpp_ticks == config.measure_ticks()
		if require_native and (over or not exact):
			_fail("headless QA did not observe a complete C++ window")
			return
	_segment.notes["ended_early"] = over
	_segment.notes["unix_end"] = snappedf(Time.get_unix_time_from_system(), 0.001)
	var history := _session._review.frame_history
	if config.trace and history != null:
		history.tracing = false
		DrawProbe.enabled = false
		_report.trace_rows = history.trace_rows.duplicate()
		_report.meta["draw_parts_us"] = DrawProbe.parts.duplicate()
		_report.meta["draw_part_calls"] = DrawProbe.part_calls.duplicate()
		history.trace_rows.clear()
	_close()
	if config.stop_after_battle:
		_done()
		return
	if over:
		_settle(Time.get_ticks_usec())
	else:
		_finish()


func _finish() -> void:
	_enter(State.FINISH, config.finish_speed)
	_open(BenchSegment.OTHER, "raid_finish" if _raid else "finish", config.finish_speed)


## The battle has a winner: measure the switch to the night (or the end of the campaign).
func _settle(now: int) -> void:
	_close()
	_phase_from = PHASE.RAID if _raid else PHASE.ASSAULT
	_requested = now
	_switched = -1
	_enter(State.SETTLE)
	_open(BenchSegment.CHANGE, "raid_to_night" if _raid else "battle_to_night", 0.0)


func _wait_night(campaign: CampaignState, story_open: bool, now: int) -> void:
	var phase := campaign.phase
	if _switched < 0:
		if phase not in [PHASE.ASSAULT, PHASE.RAID] or story_open:
			_mark_switch(now, phase)
			_segment.name = ("raid_to_" if _raid else "battle_to_") + _phase_name(phase)
		elif (now - _requested) / 1_000_000.0 > config.switch_max_s:
			_fail("the battle's end did not reach the night")
		return
	if (now - _switched) / 1_000_000.0 < config.night_s:
		return
	_close()
	if phase != PHASE.NIGHT or story_open or _day_changes >= MAX_DAY_CHANGES:
		_done()
		return
	_day_changes += 1
	_request_advance(BenchSegment.CHANGE, "night_to_next", now)
	_enter(State.DAWN)


func _wait_dawn(campaign: CampaignState, story_open: bool, now: int) -> void:
	var phase := campaign.phase
	if _switched < 0:
		if phase != PHASE.NIGHT or story_open:
			_mark_switch(now, phase)
			_segment.name = "night_to_" + _phase_name(phase)
			if phase == PHASE.RAID and not story_open:
				_close()
				_raid = true
				_finish()
		elif (now - _requested) / 1_000_000.0 > config.switch_max_s:
			_fail("the night did not end")
		return
	if (now - _switched) / 1_000_000.0 >= config.dawn_s:
		_close()
		_done()


## Clicks "next" (morning: to battle; night: to the next day) and opens its change segment.
func _request_advance(kind: String, segment_name: String, now: int) -> void:
	_phase_from = _session._campaign.state.phase
	_requested = now
	_switched = -1
	_session._campaign.receive("advance", "")
	_open(kind, segment_name, 0.0)


func _switch_seen(campaign: CampaignState, now: int) -> bool:
	if campaign.phase not in [PHASE.ASSAULT, PHASE.RAID]:
		return false
	_mark_switch(now, campaign.phase)
	return true


## The new phase is on screen: its world was built in the frame before this one.
func _mark_switch(now: int, phase: int) -> void:
	_switched = now
	_segment.notes["switch_ms"] = snappedf((now - _requested) / 1000.0, 0.001)
	_segment.notes["phase_from"] = _phase_name(_phase_from)
	_segment.notes["phase_to"] = _phase_name(phase)


func _battle_over(world: SimWorld, campaign: CampaignState) -> bool:
	return (
		world.get_winner() != SimWorld.NO_WINNER
		or campaign.phase not in [PHASE.ASSAULT, PHASE.RAID]
	)


func _enter(next: State, speed: float = -1.0) -> void:
	StartupTrace.mark("bench.state_%s" % State.keys()[next])
	state = next
	_state_start = Time.get_ticks_usec()
	if speed > 0.0:
		_session.ticker.time_scale = speed
		_session.ticker.paused = false


func _open(kind: String, segment_name: String, speed: float) -> void:
	_segment = BenchSegment.new(segment_name, kind, speed)
	_segment_start = Time.get_ticks_usec()
	segments.append(_segment)


func _close() -> void:
	_segment = null


## The opening view plus the route's offset and zoom; measured windows follow the route from
## their start, the rest of the run holds its first key.
func _place_camera(now: int) -> void:
	if not _homed:
		return
	var measured := _segment != null and _segment.kind != BenchSegment.OTHER
	var elapsed := (now - _segment_start) / 1_000_000.0 if measured else 0.0
	if (
		state == State.BATTLE
		and not config.journal.commands.is_empty()
		and not config.camera_wall_clock
	):
		# The same pose at the same completed tick, even when a job overruns.
		elapsed = (
			maxi(0, _segment.end_tick - _battle_from) / (SimWorld.TICK_RATE * config.battle_speed)
		)
	var at := config.camera_at(elapsed)
	var camera := _session._camera
	camera.zoom = Vector2.ONE * at.z
	camera.center_on(Vector2(_home.x + at.x, _home.y + at.y))


func _done() -> void:
	state = State.DONE
	if _qa_headless:
		var journal := config.journal
		if not journal.commands.is_empty():
			print("BENCH_QA_JOURNAL %d %d %s" % [journal.seed, journal.cursor, journal.digest])
		StartupTrace.mark("bench.qa_done")
		print("BENCH_QA_DONE")
		get_tree().quit(0)
		return
	var size := get_window().size
	_report.meta["window"] = "%dx%d" % [size.x, size.y]
	_report.meta["vsync"] = DisplayServer.window_get_vsync_mode()
	_report.meta["max_fps"] = Engine.max_fps
	_report.meta["camera_home"] = [snappedf(_home.x, 0.01), snappedf(_home.y, 0.01)]
	_report.meta["seconds_total"] = snappedf((Time.get_ticks_usec() - _begun) / 1e6, 0.01)
	var problem := _report.write("ok", "", segments)
	if not problem.is_empty():
		printerr("BENCH_FAILED " + problem)
		get_tree().quit(3)
		return
	print("BENCH_DONE " + ProjectSettings.globalize_path(_report.stem()))
	get_tree().quit(0)


func _fail(reason: String) -> void:
	StartupTrace.mark("bench.failed")
	state = State.DONE
	printerr("BENCH_FAILED " + reason)
	if not _qa_headless and not _report.folder.is_empty():
		_report.write("failed", reason, segments)
	get_tree().quit.call_deferred(2)


func _machine(args: Dictionary) -> Dictionary:
	StartupTrace.mark("bench.window_size")
	var size := DisplayServer.window_get_size()
	StartupTrace.mark("bench.screen_refresh")
	var hz := DisplayServer.screen_get_refresh_rate()
	StartupTrace.mark("bench.os_and_gpu")
	var meta := {
		"label": _report.label,
		"run": _report.run,
		"commit": str(args.get("bench-commit", "unknown")),
		"version": BugReport.build_version(),
		"debug_build": OS.is_debug_build(),
		"engine": Engine.get_version_info().get("string", ""),
		"os": "%s %s" % [OS.get_name(), OS.get_version()],
		"cpu": "%s (%d threads)" % [OS.get_processor_name(), OS.get_processor_count()],
		"gpu": RenderingServer.get_video_adapter_name(),
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"gpu_api": RenderingServer.get_video_adapter_api_version(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"window": "%dx%d" % [size.x, size.y],
		"refresh_hz": hz if is_finite(hz) and hz > 0.0 else null,
	}
	StartupTrace.mark("bench.renderer_query_returned")
	meta.merge(SimPathProbe.build_facts())
	return meta


static func _phase_name(phase: int) -> String:
	return str(CampaignState.Phase.keys()[phase]).to_lower() if phase >= 0 else ""
