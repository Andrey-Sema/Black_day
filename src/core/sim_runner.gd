class_name SimRunner
extends RefCounted
## Runs SimWorld ticks on a worker thread so the main thread only renders.
## Protocol (all calls from the main thread):
##   1. collect()  — at the start of a frame: waits for the previous job, returns its events.
##      After it returns, the world may be read freely (UI, drawing) until start().
##   2. queue_command() — any time; commands are handed to the world between jobs.
##   3. start(n)   — after drawing (RenderingServer.frame_pre_draw): runs n ticks in background.
## Determinism is preserved: ticks and commands happen in the same order as a plain loop.
##
## A job may outlast a frame (a heavy tick, or several at x3). Then the frame must not block
## in collect(): it checks is_ready(), and while the job runs it leaves the world alone (the
## picture on screen stays as last drawn, the camera still moves) and only schedule()s the
## ticks that came due. start_due() runs them all, up to MAX_BACKLOG, once the job is joined.

## Most ticks waiting for a slow job. Like FixedTicker.MAX_TICKS_PER_FRAME, the rest is
## dropped: the battle slows down instead of falling ever further behind.
const MAX_BACKLOG: int = FixedTicker.MAX_TICKS_PER_FRAME

## World meta: this battle is fought by the script simulation because the owner could not.
const RESERVE: StringName = PlayerCaptainDeployment.RESERVE

const Live = preload("res://src/core/siege_live.gd")
var live: Live
var world: SimWorld
var last_job_usec: int = 0  ## wall time of the last background job
var last_tick_count: int = 0
var jobs: int = 0  ## background jobs finished so far (read after collect())
var refusal: String = ""  ## why queue_command() last said no (for the reports)
var held_frames: int = 0  ## frames that skipped the world because a job was still running
## Called on the worker with the world after the job's last tick (not counted in
## last_job_usec). It may only read the world: the view packs its next frame's input here.
var after_job: Callable = Callable()
var last_after_job_usec: int = 0  ## wall time of after_job in the last job

## Read timing buffers only after collect(). The normal game enables phase probes for F9.
var measure_phases: bool = false
var last_phases_usec: Dictionary[StringName, int] = {}
var last_ticks_usec := PackedInt64Array()
var last_queue_usec: int = 0
var dropped_ticks: int = 0
var last_finished_usec: int = -1  ## worker result ready, observed only after collect()
var _scheduled_usec: int = 0
var _phase_start_usec: int = 0
var _backlog: int = 0

var _task_id: int = -1
var _job_ticks: int = 0
var _job_events: Array[SimEvent] = []
var _job_diagnostics: PackedStringArray = []
var _pending: Array[SimCommand] = []
var _threaded: bool = true


func _init(p_world: SimWorld, threaded: bool = true) -> void:
	world = p_world
	_threaded = threaded


func begin_assault(state: CampaignState, generation: int) -> bool:
	return _begin_owner(state, generation, false)


func begin_defense(state: CampaignState, generation: int) -> bool:
	return _begin_owner(state, generation, true)


func _begin_owner(state: CampaignState, generation: int, defense: bool) -> bool:
	if live != null or is_running() or jobs != 0 or not _pending.is_empty():
		return false
	var candidate := Live.new()
	if not candidate.open(world, state, generation, defense):
		return false
	live = candidate
	return true


## Takes the battle from an owner that stopped and goes on with the script simulation from the
## last world it showed (docs/CORE_STABILITY.md). Between jobs only. One way: the owner is gone.
func hand_over() -> void:
	assert(not is_running(), "SimRunner.hand_over while a job is running")
	var reason := live.stopped if live != null else ""
	live = null
	world.cpp_owner = null
	world.cpp_generation = 0
	world.cpp_failed = false
	world.set_meta(RESERVE, true)
	if not reason.is_empty():
		world.set_meta(&"native_refusal", reason)


func is_running() -> bool:
	return _task_id != -1


## True when collect() will not wait: no job, or the job has finished its ticks.
func is_ready() -> bool:
	return _task_id == -1 or WorkerThreadPool.is_task_completed(_task_id)


## Ticks that came due this frame; they run at the next start_due().
func schedule(ticks: int) -> void:
	var due := _backlog + maxi(ticks, 0)
	dropped_ticks += maxi(0, due - MAX_BACKLOG)
	_backlog = mini(due, MAX_BACKLOG)


## Ticks scheduled and not started yet.
func backlog() -> int:
	return _backlog


## After drawing: starts the scheduled ticks (and hands over queued commands) unless a job is
## still running, in which case they wait for a later frame.
func start_due(until_tick: int = -1) -> void:
	if is_running():
		return
	var ticks := _backlog
	# Only benchmark callers pin phase boundaries. Keep unconsumed ticks due for the next phase.
	if until_tick >= 0:
		ticks = mini(ticks, maxi(0, until_tick - world.tick))
	_backlog -= ticks
	start(ticks)


## Forgets scheduled ticks (a new battle, or the battle stopped).
func drop_backlog() -> void:
	_backlog = 0


## Returns false if the world rejected it (reason is in the world's diagnostics).
func queue_command(cmd: SimCommand) -> bool:
	refusal = ""
	if live != null:
		var taken := not is_running() and live.queue(world, cmd)
		if not taken:
			refusal = "ticks are running" if is_running() else Live.refusal()
		return taken
	if is_running():
		_pending.append(cmd)  # handed over in start(), validated there
		return true
	if world.queue_command(cmd):
		return true
	refusal = cmd.validate(world) if cmd != null else "no command"
	return false


## Orders accumulated on the main thread while a job was outstanding.
func deferred_count() -> int:
	return _pending.size()


func start(ticks: int) -> void:
	assert(not is_running(), "SimRunner.start while a job is running")
	for cmd in _pending:
		world.queue_command(cmd)
	_pending.clear()
	if (
		ticks <= 0
		or (live != null and (not live.stopped.is_empty() or live.winner != SimWorld.NO_WINNER))
	):
		return
	_job_ticks = ticks
	_scheduled_usec = Time.get_ticks_usec()
	if _threaded:
		_task_id = WorkerThreadPool.add_task(_run, false, "sim ticks")
	else:
		_run()


## Waits for the running job without consuming its events. A snapshot can safely read the
## world while leaving those events for the next display frame.
func join() -> void:
	if _task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


## Waits for the running job (if any) and returns the events of every tick it ran.
func collect() -> Array[SimEvent]:
	join()
	var events := _job_events
	_job_events = []
	return events


func drain_diagnostics() -> PackedStringArray:
	var out := _job_diagnostics
	_job_diagnostics = PackedStringArray()
	out.append_array(world.drain_diagnostics())
	return out


## Worker thread: touches only the world and the job buffers (and after_job, which reads).
func _run() -> void:
	var started := Time.get_ticks_usec()
	last_queue_usec = started - _scheduled_usec
	last_phases_usec.clear()
	last_ticks_usec.resize(_job_ticks)
	var probe := _record_phase if measure_phases else Callable()
	var ran := 0
	for i in _job_ticks:
		var before := Time.get_ticks_usec()
		_phase_start_usec = before
		if live != null:
			if not live.advance(world):
				break
		else:
			world.step(probe)
		ran += 1
		last_ticks_usec[i] = Time.get_ticks_usec() - before
		if live == null:
			_job_events.append_array(world.events)
			_job_diagnostics.append_array(world.drain_diagnostics())
	if live != null:
		if not live.present(world, _job_events):
			ran = 0
		_job_diagnostics.append_array(world.drain_diagnostics())
	last_ticks_usec.resize(ran)
	last_tick_count = ran
	var ticked := Time.get_ticks_usec()
	last_job_usec = ticked - started
	jobs += 1
	last_after_job_usec = 0
	if after_job.is_valid():
		after_job.call(world)
		last_after_job_usec = Time.get_ticks_usec() - ticked
	if measure_phases:
		last_finished_usec = ticked + last_after_job_usec


func _record_phase(phase: StringName) -> void:
	var now := Time.get_ticks_usec()
	if not last_phases_usec.has(phase):
		last_phases_usec[phase] = 0
	last_phases_usec[phase] += now - _phase_start_usec
	_phase_start_usec = Time.get_ticks_usec()
