class_name SiegeDisplayPump
extends RefCounted
## Steps a siege owner on a worker thread, as SimRunner does for SimWorld, and after each job
## hands its display one snapshot plus the event queue since the display's cursor. The owner
## needs step(commands), snapshot() and display_events(generation, after, limit)
## (SiegeTestSource; NativeSiegeSession once it publishes the queue). frame() is never called.
## The main thread may call display.take() at any time, even while a job runs: it gets the
## newest finished job. Commands queued before start() go to the job's steps in order.

## Events asked for in one display_events() call; a job reads until a packet comes back short.
const LIMIT: int = 1024

var source: Object
var display: SiegeDisplay
var generation: int
## Steps the owner refused (finished battle, stale generation, failure). A job stops at one.
var refused: int = 0
var jobs: int = 0
## Owner reads per job, for the cost check: snapshots built and event packets read.
var snapshots_read: int = 0
var packets_read: int = 0

var _threaded: bool
var _task_id: int = -1
var _job_ticks: int = 0
var _queued: Array[PackedInt64Array] = []
var _job_commands: Array[PackedInt64Array] = []


func _init(
	p_source: Object, p_display: SiegeDisplay, p_generation: int, threaded: bool = true
) -> void:
	source = p_source
	display = p_display
	generation = p_generation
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
	publish_now()
	jobs += 1


## Reads the owner once (between jobs or on the job's thread) and publishes it.
func publish_now() -> SiegeDisplay.Result:
	var packets: Array[PackedInt64Array] = []
	var after := display.cursor()
	while true:
		var packet: PackedInt64Array = source.call(&"display_events", generation, after, LIMIT)
		packets_read += 1
		packets.append(packet)
		var stream := SiegeEventStream.read(packet)
		if not stream.valid or stream.events.size() < LIMIT:
			break
		after = stream.events[-1].serial
	var snapshot: PackedInt64Array = source.call(&"snapshot")
	snapshots_read += 1
	return display.publish(snapshot, packets)
