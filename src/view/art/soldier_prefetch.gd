class_name SoldierPrefetch
extends RefCounted
## The camera-only regroup of SoldierArtNative (which soldiers the next cull cell shows, per
## atlas, back to front, with their per-tick columns), worked out ahead on the
## WorkerThreadPool while the camera is still inside the current cell. When the view then
## crosses into that cell on the same tick, the main thread takes the ready lists instead of
## calling NativeSprites.regroup and select itself (docs/performance/SOLDIER_PREFETCH.md).
##
## A job reads only an immutable snapshot: the column set the last regroup used (the
## simulation worker's prepare writes the other set), copies of the hit and strike timers,
## and plain numbers. It writes only its own lists. SceneTree, world objects and the
## RenderingServer stay on the main thread. The kernel object is shared with the main
## thread's glide, which touches other members; at most one job uses it at a time, and the
## main thread settles that job (cancels it before it starts, or waits while it runs) before
## its own regroup or reset. A job that does not match what the frame needs is dropped.

enum State { PENDING, RUNNING, DONE, CANCELLED }

## How many frames ahead, along the camera's last step, the next cull cell is looked for. A
## job takes well under a frame; looking further only adds jobs that a new tick makes stale
## (each costs the main thread a queueing and freeing its lists).
const LOOKAHEAD: int = 2

## Off: every camera-only regroup runs on the main thread (A/B in profile_sprite_prefetch.gd).
static var enabled: bool = false


## What the main thread has seen of the jobs (counts and microseconds), for the profilers.
class Stats:
	var offered: int = 0  ## jobs handed to the pool
	var hits: int = 0  ## camera-only regroups that took a ready job
	var unstarted: int = 0  ## jobs cancelled before they started (still queued)
	var stale: int = 0  ## finished jobs for another cell, tick, world or timers
	var busy: int = 0  ## offers skipped because the previous job was running
	var waits: int = 0  ## main-thread waits for a running job
	var wait_usec: int = 0
	var work_usec: int = 0  ## worker time of the finished jobs
	var ready_usec: int = 0  ## sum over hits: offered -> finished
	var spare_usec: int = 0  ## sum over hits: finished -> taken

	func reset() -> void:
		offered = 0
		hits = 0
		unstarted = 0
		stale = 0
		busy = 0
		waits = 0
		wait_usec = 0
		work_usec = 0
		ready_usec = 0
		spare_usec = 0


## One prepared regroup. Inputs are set on the main thread before the job is queued and are
## not written again; outputs are written by the worker and read after it is DONE.
class Job:
	extends RefCounted
	## Guarded by the owner's lock.
	var state := State.PENDING
	var task: int = -1
	var sprites: Object
	var columns: SoldierArtNative.Columns
	var flashes: Dictionary
	var strikes: Dictionary
	var world_id: int = 0
	var tick: int = -1
	var cull := Rect2()
	var batch_count: int = 0
	var limit: int = 0
	var timers: int = 0
	var offered_usec: int = 0
	var started_usec: int = 0
	var finished_usec: int = 0
	## Per atlas: gather indices back to front, and the nine select columns.
	var orders: Array[PackedInt32Array] = []
	var selected: Array[Array] = []
	var ok: bool = false


var stats := Stats.new()
var _lock := Mutex.new()
var _job: Job = null
## Jobs whose tasks were not waited for yet (Godot needs every task waited for once).
var _retired: Array[Job] = []


## Hands the regroup for [param cull] to the pool unless that job is already there. Skipped
## while the previous job runs: only one job uses the kernel at a time.
func offer(
	sprites: Object,
	columns: SoldierArtNative.Columns,
	art: SoldierArt,
	world: SimWorld,
	cull: Rect2,
	timers: int
) -> void:
	reap()
	var tick := world.tick
	if _job != null:
		_lock.lock()
		var state := _job.state
		var same := _job.cull == cull and _job.tick == tick and _job.columns == columns
		if state == State.PENDING and not same:
			_job.state = State.CANCELLED
		_lock.unlock()
		if same and state != State.CANCELLED:
			return
		if state == State.RUNNING:
			stats.busy += 1
			return
		if state == State.PENDING:
			stats.unstarted += 1
		elif state == State.DONE:
			stats.stale += 1
			stats.work_usec += _job.finished_usec - _job.started_usec
		_retire(_job)
		_job = null
	var job := Job.new()
	job.sprites = sprites
	job.columns = columns
	job.flashes = art.flashes.duplicate()
	job.strikes = art.strikes.duplicate()
	job.world_id = world.get_instance_id()
	job.tick = tick
	job.cull = cull
	job.batch_count = art._batch_list.size()
	job.limit = art._instance_limit
	job.timers = timers
	job.offered_usec = Time.get_ticks_usec()
	job.task = WorkerThreadPool.add_task(
		SoldierPrefetch._work.bind(job, _lock), true, "soldier prefetch"
	)
	_job = job
	stats.offered += 1


## Main thread, before a camera-only regroup: the finished job for exactly this frame's
## cell, tick and timers, or null. Either way no job uses the kernel afterwards.
func take(world: SimWorld, cull: Rect2, limit: int, timers: int) -> Job:
	var job := _settled()
	if job == null:
		return null
	stats.work_usec += job.finished_usec - job.started_usec
	var fits := (
		job.ok
		and job.world_id == world.get_instance_id()
		and job.tick == world.tick
		and job.cull == cull
		and job.limit == limit
		and job.timers == timers
	)
	if not fits:
		stats.stale += 1
		return null
	stats.hits += 1
	stats.ready_usec += job.finished_usec - job.offered_usec
	stats.spare_usec += Time.get_ticks_usec() - job.finished_usec
	return job


## Main thread, before a regroup on a new tick or a reset: no job uses the kernel afterwards.
func settle() -> void:
	var job := _settled()
	if job != null:
		stats.stale += 1
		stats.work_usec += job.finished_usec - job.started_usec


## Waits for the tasks of finished or cancelled jobs (they no longer touch anything).
func reap() -> void:
	var i := 0
	while i < _retired.size():
		var task := _retired[i].task
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
			_retired.remove_at(i)
		else:
			i += 1


## Teardown: settles the job and waits for every task, queued ones too.
func drain() -> void:
	settle()
	for job in _retired:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_retired.clear()


## The current job, finished, or null when there was none or it had not started (then it is
## cancelled and will not start). Waits only for a job that is already running.
func _settled() -> Job:
	reap()
	var job := _job
	if job == null:
		return null
	_job = null
	_lock.lock()
	var state := job.state
	if state == State.PENDING:
		job.state = State.CANCELLED
	_lock.unlock()
	if state == State.PENDING:
		stats.unstarted += 1
		_retire(job)
		return null
	if state == State.RUNNING:
		var start := Time.get_ticks_usec()
		WorkerThreadPool.wait_for_task_completion(job.task)
		stats.waits += 1
		stats.wait_usec += Time.get_ticks_usec() - start
	else:
		WorkerThreadPool.wait_for_task_completion(job.task)
	job.task = -1
	return job


func _retire(job: Job) -> void:
	if job.task >= 0:
		_retired.append(job)


## Worker thread: the kernel's regroup without advancing the gait (camera only) and its
## select per atlas, over the job's snapshot. Touches nothing outside the job and the
## kernel's regroup members.
static func _work(job: Job, lock: Mutex) -> void:
	lock.lock()
	var cancelled := job.state == State.CANCELLED
	if not cancelled:
		job.state = State.RUNNING
	lock.unlock()
	if cancelled:
		return
	job.started_usec = Time.get_ticks_usec()
	job.ok = _select(job)
	job.finished_usec = Time.get_ticks_usec()
	lock.lock()
	job.state = State.DONE
	lock.unlock()


static func _select(job: Job) -> bool:
	var c := job.columns
	var lists: Array = job.sprites.call(
		&"regroup",
		c.ids,
		c.ends,
		c.heights,
		c.velocities,
		c.speeds,
		c.alongs,
		c.squad_x,
		c.batches,
		job.cull,
		job.batch_count,
		job.limit,
		false,
		false
	)
	if lists.size() != job.batch_count:
		return false
	for b in job.batch_count:
		if typeof(lists[b]) != TYPE_PACKED_INT32_ARRAY:
			return false
		var order: PackedInt32Array = lists[b]
		var columns: Array = job.sprites.call(
			&"select",
			order,
			c.ids,
			c.starts,
			c.ends,
			c.heights,
			c.slots,
			c.teams,
			c.sizes,
			c.velocities,
			c.speeds,
			c.states,
			c.run_ticks,
			c.cooldowns,
			c.intervals,
			c.kinds,
			job.flashes,
			job.strikes,
			job.tick
		)
		if not SoldierArtNative.valid_columns(columns, order.size()):
			return false
		job.orders.append(order)
		job.selected.append(columns)
	return true
