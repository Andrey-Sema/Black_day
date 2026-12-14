class_name SiegeDisplayPump
extends RefCounted
## Steps a siege owner (SiegeSession or SiegeTestSource: step(commands) and frame()) on a
## worker thread, as SimRunner does for SimWorld, and publishes every step to a SiegeDisplay.
## The main thread may call display.take() at any time, even while a job runs: it gets the
## newest finished step. Commands queued before start() go to the job's first step.

var source: Object
var display: SiegeDisplay
## Steps the owner refused (finished battle, stale generation, failure). A job stops at one.
var refused: int = 0
var jobs: int = 0

var _threaded: bool
var _task_id: int = -1
var _job_ticks: int = 0
var _queued: Array[PackedInt64Array] = []
var _job_commands: Array[PackedInt64Array] = []


func _init(p_source: Object, p_display: SiegeDisplay, threaded: bool = true) -> void:
	source = p_source
	display = p_display
	_threaded = threaded


## Commands for one step (the owner's flat command packet), in the order they will run.
func queue(commands: PackedInt64Array) -> void:
	_queued.append(commands)


func is_running() -> bool:
	return _task_id != -1 and not WorkerThreadPool.is_task_completed(_task_id)


func start(ticks: int) -> void:
	wait()
	if ticks <= 0:
		return
	_job_ticks = ticks
	_job_commands = _queued
	_queued = []
	if _threaded:
		_task_id = WorkerThreadPool.add_task(_run, false, "siege owner ticks")
	else:
		_run()


## Waits for the running job, if any. Safe to call when none runs.
func wait() -> void:
	if _task_id != -1:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


func _run() -> void:
	for i in _job_ticks:
		var commands := _job_commands[i] if i < _job_commands.size() else PackedInt64Array()
		if not source.call(&"step", commands):
			refused += 1
			break
		var frame: Dictionary = source.call(&"frame")
		display.publish(frame)
	jobs += 1
