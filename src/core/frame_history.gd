# gdlint: disable=max-file-lines
class_name FrameHistory
extends RefCounted
## One row per completed wall-clock second plus an optional bounded F9 flight recorder.
## Time runs from the beginning of one sandbox _process to the beginning of the next.

enum Stage { COLLECT_REVIEW, CAMPAIGN, HUD, TERRAIN, SPRITES, FEEDBACK, HELD }

## Fixed vocabulary only. Never include order data, positions or object IDs in a report.
enum Event {
	NEW_BATTLE,
	STORY,
	CAMPAIGN,
	FORTIFY,
	RESTORE,
	ACCEPTED,
	REJECTED,
	MOUNT_REQUEST,
	SCENARIO,
	PANEL_BIND,
	NEW_ATLAS,
	LANDSCAPE,
	VILLAGE,
}

const Flight = preload("res://src/core/f9_flight.gd")
const RenderProbe = preload("res://src/core/render_probe.gd")

const BUCKET_USEC: int = 1_000_000
const WINDOW_SECONDS: int = 300
const HISTORY_USEC: int = WINDOW_SECONDS * BUCKET_USEC
const MAX_TIMINGS: int = 4096
const AB_BUCKETS: int = 10
const STAGES: Array[String] = [
	"collect_review", "campaign", "hud", "terrain", "sprites", "feedback", "held"
]


class Interval:
	var frames: int = 0
	var longest: int = 0
	var over_33: int = 0
	var over_100: int = 0
	var held: int = 0
	var backlog: int = 0
	var drops: int = 0
	var frame_times := PackedInt64Array()
	var tick_times := PackedInt64Array()
	var ticks: int = 0
	var tick_usec: int = 0
	var slow_tick: int = 0
	## The ticks' own time, without the hand-over to Godot inside the same job.
	var sim_usec: int = 0
	## Hand-over of a finished job to Godot: publishing/projecting the state in the job after
	## its ticks, plus after_job (the drawing snapshot). Per job, not per tick.
	var handover_usec: int = 0
	var handover_max: int = 0
	var jobs: int = 0
	var after_usec: int = 0
	var max_after_usec: int = 0
	var queue_usec: int = 0
	var max_queue_usec: int = 0
	var draw_calls: int = 0
	var context: Dictionary = {}
	var mixed: bool = false
	var ab_camera := Vector2.INF
	var ab_view := Vector2.ZERO
	var ab_zoom: float = 0.0
	var ab_view_changed: bool = false
	var ab_draw_known: bool = true
	var phases: Dictionary[StringName, int] = {}
	var stage_totals := PackedInt64Array()
	var worst: Dictionary = {}
	var spans: int = 0
	var to_pre: int = 0
	var drawing: int = 0
	var to_next: int = 0
	var pre_times := PackedInt64Array()
	var draw_times := PackedInt64Array()
	var after_times := PackedInt64Array()
	var missing_outside: int = 0
	var measured: int = 0
	var longest_hold: int = 0
	var events: Dictionary = {}
	var age_times := PackedInt64Array()
	var ages: int = 0
	var age_sum: int = 0
	var age_max: int = 0
	var deferred: int = 0
	var generation: int = 0
	var root := RenderTimes.new()
	var ground := RenderTimes.new()

	func _init() -> void:
		stage_totals.resize(STAGES.size())


class RenderTimes:
	var cpu: float = 0.0
	var gpu: float = 0.0
	var peak: float = 0.0
	var cpu_count: int = 0
	var gpu_count: int = 0

	func add(cpu_ms: float, gpu_ms: float) -> void:
		if cpu_ms > 0.0:
			cpu += cpu_ms
			cpu_count += 1
		if gpu_ms > 0.0:
			gpu += gpu_ms
			gpu_count += 1
			peak = maxf(peak, gpu_ms)

	func merge(other: RenderTimes) -> void:
		cpu += other.cpu
		gpu += other.gpu
		peak = maxf(peak, other.peak)
		cpu_count += other.cpu_count
		gpu_count += other.gpu_count

	func write(row: Dictionary, prefix: String) -> void:
		if cpu_count > 0:
			row[prefix + "cpu_ms"] = snappedf(cpu / cpu_count, 0.01)
			row[prefix + "cpu_samples"] = cpu_count
		if gpu_count > 0:
			row[prefix + "gpu_ms"] = snappedf(gpu / gpu_count, 0.01)
			row[prefix + "gpu_max_ms"] = snappedf(peak, 0.01)
			row[prefix + "gpu_samples"] = gpu_count


## Which simulation actually ran (GDScript, native modules or the C++ core), for F9.
var route := SimRoute.new()
var flight: Flight
var trace_camera := Vector2.ZERO
var trace_landscape_usec: int = -1
var trace_ground_usec: int = -1
var _start_usec: int = -1
var _last_usec: int = -1
var _samples: Array[Dictionary] = []
var _current := Interval.new()
var _ab_times: Array[PackedInt64Array] = []
var _ab_camera := Vector2.INF
var _runner_id: int = 0
var _jobs_seen: int = 0
var _pre_draw: int = 0
var _post_draw: int = 0
var _signals: int = 0
var _hold_run: int = 0
var _generation: int = 0
var _completed_world: int = 0
var _completed_tick: int = -1
var _completed_at: int = -1
var _stage_start: int = 0
var _parts := PackedInt64Array()
var _frame_mode: String = ""
var _frame_tick: int = 0
var _frame_day: int = 0
var _frame_held: bool = false
var _frame_speed: float = 0.0
var _frame_units: int = 0
var _frame_world: int = 0
var _frame_zoom: float = 0.0
var _frame_area := Vector2.ZERO
var _frame_drawn: int = 0
var _frame_calls: int = 0
var _trace_draw_calls: int = -1
var _trace_metrics := PackedInt64Array([-1, -1, -1, -1])
var _job_ticks: int = 0
var _job_total: int = 0
var _job_sim: int = 0
var _job_handover: int = 0
var _native_live: bool = false
var _render_probe: RenderProbe


func _init() -> void:
	_parts.resize(STAGES.size())


func observe(now_usec: int, viewport: RID = RID(), ground: RID = RID()) -> void:
	if now_usec <= _last_usec:
		return
	if viewport.is_valid():
		# These are engine readings available at the start of this callback, not a
		# same-frame GPU fence. Associate with the preceding row and label latest.
		observe_render(viewport, ground)
		_trace_draw_calls = roundi(
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
		)
	if _last_usec < 0:
		_start_usec = now_usec
	else:
		_frame(now_usec - _last_usec)
		if now_usec - _start_usec >= BUCKET_USEC:
			_close(now_usec)
	_last_usec = now_usec
	_stage_start = now_usec
	_parts.fill(0)
	_pre_draw = 0
	_post_draw = 0
	_signals = 0
	trace_landscape_usec = -1
	trace_ground_usec = -1
	_job_ticks = 0
	_job_total = 0
	_job_sim = 0
	_job_handover = 0


func trace(at: int, kind: String, fields: Dictionary) -> void:
	if flight != null:
		flight.event(at, _generation, _frame_tick, kind, fields)


func pre_draw(at_usec: int = -1) -> void:
	_pre_draw = Time.get_ticks_usec() if at_usec < 0 else at_usec
	_signals = 1 if _signals == 0 else -1


func post_draw(at_usec: int = -1) -> void:
	_post_draw = Time.get_ticks_usec() if at_usec < 0 else at_usec
	_signals = 2 if _signals == 1 else -1


## Nested probes: totals are NOT additional parts of the enclosing frame.
func event(kind: Event, started: int = -1) -> void:
	if _last_usec < 0:
		return
	var key := str(Event.keys()[kind]).to_lower()
	var events := _current.events
	if not events.has(key):
		events[key] = {"n": 0}
	var item: Dictionary = events[key]
	item.n = DataConvert.to_int(item.n) + 1
	if started >= 0:
		var elapsed := Time.get_ticks_usec() - started
		item.total_us = DataConvert.to_int(item.get("total_us", 0)) + elapsed
		item.max_us = maxi(DataConvert.to_int(item.get("max_us", 0)), elapsed)


## Mark the end of a non-overlapping section of the sandbox callback.
func mark(stage: int, at_usec: int = -1) -> void:
	var now := Time.get_ticks_usec() if at_usec < 0 else at_usec
	_parts[stage] = now - _stage_start
	_stage_start = now


## A held frame must not read the mutable SimWorld. Reuse the last collected state.
func scene(world: SimWorld, mode: String, day: int, speed: float) -> void:
	if _frame_world != world.get_instance_id():
		if _frame_world != 0 and _current.frames > 0:
			_current.mixed = true
		_frame_world = world.get_instance_id()
		_generation += 1
		_hold_run = 0
	if mode != "field" and mode != "attack" and mode != "defense":
		_completed_at = -1
	_frame_mode = mode
	_frame_tick = world.tick
	_frame_units = world.units.size()
	_frame_day = day
	_frame_speed = speed


func view(
	zoom: float, size: Vector2, drawn: int, calls: int, held: bool, origin := Vector2.INF
) -> void:
	_ab_camera = origin
	_frame_zoom = zoom
	_frame_area = size
	_frame_drawn = drawn
	_frame_calls = calls
	_frame_held = held


func scheduling(backlog: int, dropped: int) -> void:
	_current.backlog = maxi(_current.backlog, backlog)
	_current.drops += dropped


func _frame(usec: int) -> void:
	var b := _current
	b.frames += 1
	b.held += int(_frame_held)
	b.draw_calls += maxi(0, _frame_calls)
	b.ab_draw_known = b.ab_draw_known and _frame_calls >= 0
	b.over_33 += int(usec > 33_333)
	b.over_100 += int(usec > 100_000)
	if b.frames <= MAX_TIMINGS:
		b.frame_times.append(usec)
	if b.frames == 1:
		b.ab_camera = _ab_camera
		b.ab_view = _frame_area
		b.ab_zoom = _frame_zoom
		b.context = {
			"mode": _frame_mode, "day": _frame_day, "speed": _frame_speed, "tick_start": _frame_tick
		}
	elif not b.mixed:
		b.mixed = (
			str(b.context.mode) != _frame_mode
			or DataConvert.to_int(b.context.day) != _frame_day
			or DataConvert.to_float(b.context.speed) != _frame_speed
		)
	if not b.ab_view_changed:
		b.ab_view_changed = (
			_ab_camera != b.ab_camera or _frame_area != b.ab_view or _frame_zoom != b.ab_zoom
		)
	var measured := 0
	for i in _parts.size():
		b.stage_totals[i] += _parts[i]
		measured += _parts[i]
	var valid := (
		_render_probe == null
		and _signals == 2
		and _pre_draw >= _stage_start
		and _post_draw >= _pre_draw
		and _post_draw <= _last_usec + usec
	)
	b.measured += measured
	if flight != null:
		var end := _last_usec + usec
		(
			flight
			. frame(
				PackedInt64Array(
					[
						end,
						usec,
						_generation,
						_frame_day,
						_frame_tick,
						int(_frame_held),
						roundi(trace_camera.x),
						roundi(trace_camera.y),
						roundi(_frame_zoom * 1000.0),
						_frame_units,
						_frame_drawn,
						_trace_draw_calls,
						measured,
						_pre_draw - _stage_start if valid else -1,
						_post_draw - _pre_draw if valid else -1,
						end - _post_draw if valid else -1,
						_trace_metrics[0],
						_trace_metrics[1],
						_trace_metrics[2],
						_trace_metrics[3],
						_job_ticks,
						_job_total,
						_job_sim,
						_job_handover,
						int(_native_live),
						_parts[0],
						_parts[1],
						_parts[2],
						_parts[3],
						_parts[4],
						_parts[5],
						_parts[6],
						trace_landscape_usec,
						trace_ground_usec,
					]
				)
			)
		)
	if valid:
		b.spans += 1
		b.to_pre += _pre_draw - _stage_start
		b.drawing += _post_draw - _pre_draw
		b.to_next += _last_usec + usec - _post_draw
		if b.spans <= MAX_TIMINGS:
			b.pre_times.append(_pre_draw - _stage_start)
			b.draw_times.append(_post_draw - _pre_draw)
			b.after_times.append(_last_usec + usec - _post_draw)
	else:
		b.missing_outside += maxi(0, usec - measured)
	_hold_run = _hold_run + 1 if _frame_held else 0
	b.longest_hold = maxi(b.longest_hold, _hold_run)
	b.generation = _generation
	if (
		_completed_at >= 0
		and _stage_start >= _completed_at
		and _frame_world == _completed_world
		and _frame_tick == _completed_tick
	):
		var age := _stage_start - _completed_at
		b.ages += 1
		b.age_sum += age
		b.age_max = maxi(b.age_max, age)
		if b.ages <= MAX_TIMINGS:
			b.age_times.append(age)
	if usec > b.longest:
		b.longest = usec
		b.worst = {
			"mode": _frame_mode,
			"day": _frame_day,
			"tick": _frame_tick,
			"held": _frame_held,
			"zoom": snappedf(_frame_zoom, 0.001),
			"units": _frame_units,
			"draw_calls": _frame_calls if _render_probe == null else null,
			"process_ms": measured / 1000.0,
			"outside_ms": maxi(0, usec - measured) / 1000.0,
			"stages_ms": _stages(_parts, 1)
		}

		if valid:
			b.worst["to_pre_draw_ms"] = (_pre_draw - _stage_start) / 1000.0
			b.worst["draw_span_ms"] = (_post_draw - _pre_draw) / 1000.0
			b.worst["after_draw_ms"] = (_last_usec + usec - _post_draw) / 1000.0


func _row(elapsed: int) -> Dictionary:
	var b := _current
	var row := {
		"duration_ms": elapsed / 1000.0,
		"frames": b.frames,
		"fps": snappedf(b.frames * float(BUCKET_USEC) / elapsed, 0.01),
		"max_frame_ms": b.longest / 1000.0,
		"frames_over_33ms": b.over_33,
		"frames_over_100ms": b.over_100,
		"held_frames": b.held,
		"backlog_max": b.backlog,
		"dropped_ticks": b.drops,
		"ticks": b.ticks,
		"jobs": b.jobs,
		"mixed": b.mixed,
		"worst_frame": b.worst,
		"process_stages_ms": _stages(b.stage_totals, b.frames),
		"draw_calls":
		snappedf(float(b.draw_calls) / b.frames, 0.1) if _render_probe == null else null,
		"tick_end": _frame_tick,
		"mode_end": _frame_mode,
		"day_end": _frame_day,
		"speed_end": _frame_speed,
		"units": _frame_units,
		"drawn_positions": _frame_drawn,
		"zoom": snappedf(_frame_zoom, 0.001),
		"view_width": roundi(_frame_area.x),
		"view_height": roundi(_frame_area.y),
	}
	row.merge(b.context)
	# Exact additive totals across the bucket, normalized by valid samples downstream.
	row["frame_spans"] = {
		"measured_us": b.measured,
		"valid": b.spans,
		"missing": b.frames - b.spans,
		"unattributed_us": b.missing_outside,
	}
	if b.spans > 0:
		var spans: Dictionary = row.frame_spans
		spans.to_pre_draw_us = b.to_pre
		spans.draw_span_us = b.drawing
		spans.after_draw_us = b.to_next
		_percentiles(spans, "to_pre_draw", b.pre_times, b.spans)
		_percentiles(spans, "draw_span", b.draw_times, b.spans)
		_percentiles(spans, "after_draw", b.after_times, b.spans)
	row["held_streak_max"] = b.longest_hold
	row["world_generation_end"] = b.generation
	row["snapshot_age_samples"] = b.ages
	if b.ages > 0:
		row["snapshot_age_ms"] = _mean(b.age_sum, b.ages)
		row["snapshot_age_max_ms"] = b.age_max / 1000.0
		_percentiles(row, "snapshot_age", b.age_times, b.ages)
	if not b.events.is_empty():
		row["activity"] = b.events
	if b.deferred > 0:
		row["deferred_orders"] = b.deferred
	_percentiles(row, "frame", b.frame_times, b.frames)
	_percentiles(row, "tick", b.tick_times, b.ticks)
	_costs(row, b, elapsed)
	if b.jobs > 0:
		row["after_job_ms"] = _mean(b.after_usec, b.jobs)
		row["after_job_max_ms"] = b.max_after_usec / 1000.0
		row["worker_queue_ms"] = _mean(b.queue_usec, b.jobs)
		row["worker_queue_max_ms"] = b.max_queue_usec / 1000.0
	if not b.phases.is_empty():
		var phases := {}
		for key in b.phases:
			phases[key] = _mean(b.phases[key], b.ticks)
		row["tick_phases_ms"] = phases
	return row


func _close(now: int) -> void:
	var b := _current
	var elapsed := now - _start_usec
	var row := _row(elapsed)
	_ab_times.append(b.frame_times)
	if _ab_times.size() > AB_BUCKETS:
		_ab_times.pop_front()
	# Keep only totals needed for correct duration- and sample-weighted summaries.
	_samples.append(
		{
			"end": now,
			"elapsed": elapsed,
			"row": row,
			"ab_camera": b.ab_camera,
			"ab_view": b.ab_view,
			"ab_zoom": b.ab_zoom,
			"ab_view_changed": b.ab_view_changed,
			"ab_draw_known": b.ab_draw_known,
			"ab_draw_calls": b.draw_calls,
			"root": b.root,
			"ground": b.ground,
			"tick_usec": b.tick_usec,
			"slow_tick": b.slow_tick,
			"sim_usec": b.sim_usec,
			"handover_usec": b.handover_usec,
			"handover_max": b.handover_max,
			"jobs": b.jobs
		}
	)
	while now - DataConvert.to_int(_samples.front().end) >= HISTORY_USEC:
		_samples.pop_front()
	_current = Interval.new()
	_start_usec = now


func use_separate_render(root_viewport: RID = RID()) -> void:
	_render_probe = RenderProbe.new(root_viewport)


func request_render_probe() -> void:
	if _render_probe != null:
		_render_probe.request(_pre_draw)


func reset_render_probe() -> void:
	if _render_probe != null:
		_render_probe.reset()


func close_render_probe() -> void:
	if _render_probe != null:
		_render_probe.close()


func per_frame_draw_calls() -> int:
	if _render_probe != null:
		return -1
	return roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


func observe_render(viewport: RID, ground: RID = RID()) -> void:
	var cpu := 0.0
	var gpu := 0.0
	var ground_cpu := 0.0
	var ground_gpu := 0.0
	if _render_probe != null:
		# Separate rendering: the probe's sample only, no synchronous viewport getters.
		var sample := _render_probe.take(_last_usec)
		if sample == null:
			return
		cpu = sample.cpu_ms
		gpu = sample.gpu_ms
		observe_render_times(cpu, gpu)
	else:
		cpu = RenderingServer.viewport_get_measured_render_time_cpu(viewport)
		gpu = RenderingServer.viewport_get_measured_render_time_gpu(viewport)
		observe_render_times(cpu, gpu)
	if ground.is_valid() and _render_probe == null:
		ground_cpu = RenderingServer.viewport_get_measured_render_time_cpu(ground)
		ground_gpu = RenderingServer.viewport_get_measured_render_time_gpu(ground)
		_current.ground.add(ground_cpu, ground_gpu)
	_trace_metrics[0] = _render_us(cpu)
	_trace_metrics[1] = _render_us(gpu)
	_trace_metrics[2] = _render_us(ground_cpu)
	_trace_metrics[3] = _render_us(ground_gpu)


static func _render_us(value: float) -> int:
	return maxi(1, roundi(value * 1000.0)) if is_finite(value) and value > 0.0 else -1


func observe_render_times(cpu_ms: float, gpu_ms: float) -> void:
	_current.root.add(cpu_ms, gpu_ms)


## Only after collect(), once per job even when the next battle restarts its counter.
func observe_runner(runner: SimRunner) -> void:
	route.observe(runner)
	_native_live = runner.live != null and runner.live.stopped.is_empty()
	if _runner_id != runner.get_instance_id():
		_runner_id = runner.get_instance_id()
		_jobs_seen = 0
	if runner.jobs == _jobs_seen:
		return
	_jobs_seen = runner.jobs
	_completed_world = runner.world.get_instance_id()
	_completed_tick = runner.world.tick
	_completed_at = runner.last_finished_usec
	_current.deferred += runner.deferred_count()
	observe_job(runner.last_tick_count, runner.last_job_usec, runner.last_ticks_usec)
	var b := _current
	b.jobs += 1
	var ticks_only := 0
	for value in runner.last_ticks_usec:
		ticks_only += value
	var handover := maxi(0, runner.last_job_usec - ticks_only) + runner.last_after_job_usec
	_job_ticks = runner.last_tick_count
	_job_total = runner.last_job_usec + runner.last_after_job_usec
	_job_sim = ticks_only
	_job_handover = handover
	b.handover_usec += handover
	b.handover_max = maxi(b.handover_max, handover)
	b.after_usec += runner.last_after_job_usec
	b.max_after_usec = maxi(b.max_after_usec, runner.last_after_job_usec)
	b.queue_usec += runner.last_queue_usec
	b.max_queue_usec = maxi(b.max_queue_usec, runner.last_queue_usec)
	for key in runner.last_phases_usec:
		if not b.phases.has(key):
			b.phases[key] = 0
		b.phases[key] += runner.last_phases_usec[key]


func observe_job(ticks: int, usec: int, times: PackedInt64Array = []) -> void:
	if ticks <= 0:
		return
	var b := _current
	b.ticks += ticks
	b.tick_usec += usec
	if times.size() != ticks:
		b.sim_usec += usec
	if times.size() == ticks:
		for value in times:
			b.sim_usec += value
			b.slow_tick = maxi(b.slow_tick, value)
			if b.tick_times.size() < MAX_TIMINGS:
				b.tick_times.append(value)
	elif ticks == 1:
		b.slow_tick = maxi(b.slow_tick, usec)


func snapshot(now_usec: int) -> Dictionary:
	var samples: Array[Dictionary] = []
	var total := Interval.new()
	var duration := 0
	var lowest := INF
	var highest := 0.0
	for sample in _samples:
		var age := now_usec - DataConvert.to_int(sample.end)
		if age < 0 or age >= HISTORY_USEC:
			continue
		var raw: Dictionary = sample.row
		var row := raw.duplicate(true)
		row["seconds_ago"] = age / float(BUCKET_USEC)
		samples.append(row)
		duration += DataConvert.to_int(sample.elapsed)
		total.frames += DataConvert.to_int(row.frames)
		total.ticks += DataConvert.to_int(row.ticks)
		total.tick_usec += DataConvert.to_int(sample.tick_usec)
		total.slow_tick = maxi(total.slow_tick, DataConvert.to_int(sample.slow_tick))
		total.sim_usec += DataConvert.to_int(sample.sim_usec)
		total.handover_usec += DataConvert.to_int(sample.handover_usec)
		total.handover_max = maxi(total.handover_max, DataConvert.to_int(sample.handover_max))
		total.jobs += DataConvert.to_int(sample.jobs)
		total.root.merge(sample.root as RenderTimes)
		total.ground.merge(sample.ground as RenderTimes)
		lowest = minf(lowest, DataConvert.to_float(row.fps))
		highest = maxf(highest, DataConvert.to_float(row.fps))
	var result := {
		"window_seconds": WINDOW_SECONDS, "samples": samples, "duration_ms": duration / 1000.0
	}
	if _render_probe != null:
		result["render_capture"] = _render_probe.info(now_usec)
	# Keep a just-finished hitch when F9 is pressed before the second rolls over.
	if _current.frames > 0 and now_usec - _last_usec < HISTORY_USEC:
		result["partial"] = _row(_last_usec - _start_usec).duplicate(true)
	if not samples.is_empty():
		result["average_fps"] = snappedf(total.frames * float(BUCKET_USEC) / duration, 0.01)
		result["min_sample_fps"] = lowest
		result["max_sample_fps"] = highest
		_costs(result, total, duration)
	return result


## Last ten full buckets only. Sorting and aggregation run on F9, not on each frame.
func ab_window(now_usec: int) -> Dictionary:
	if _ab_times.size() < AB_BUCKETS or _samples.size() < AB_BUCKETS:
		return {"reason": "not_enough_seconds"}
	if now_usec - DataConvert.to_int(_samples.back().end) > 1_250_000:
		return {"reason": "stale_window"}
	if _current.mixed:
		return {"reason": "mixed_battle"}
	return F9Window.summarize(_samples.slice(-AB_BUCKETS), _ab_times, _generation)


static func _costs(row: Dictionary, b: Interval, elapsed: int) -> void:
	b.root.write(row, "render_")
	b.ground.write(row, "ground_")
	if b.frames > 0:
		row["frame_mean_ms"] = snappedf(elapsed / (1000.0 * b.frames), 0.01)
	if b.ticks > 0:
		row["ticks_per_second"] = snappedf(b.ticks * float(BUCKET_USEC) / elapsed, 0.01)
		# tick_ms is the whole job per tick (hand-over included); sim_tick_ms the ticks alone.
		row["tick_ms"] = snappedf(b.tick_usec / (1000.0 * b.ticks), 0.01)
		row["sim_tick_ms"] = snappedf(b.sim_usec / (1000.0 * b.ticks), 0.01)
		if b.slow_tick > 0:
			row["tick_max_ms"] = b.slow_tick / 1000.0
	if b.jobs > 0:
		row["handover_ms"] = snappedf(b.handover_usec / (1000.0 * b.jobs), 0.01)
		row["handover_max_ms"] = b.handover_max / 1000.0


static func _mean(usec: int, count: int) -> float:
	return snappedf(usec / (1000.0 * count), 0.001)


static func _stages(values: PackedInt64Array, count: int) -> Dictionary:
	var out := {}
	for i in STAGES.size():
		if values[i] > 0:
			out[STAGES[i]] = _mean(values[i], count)
	return out


static func _percentiles(
	row: Dictionary, prefix: String, values: PackedInt64Array, count: int
) -> void:
	if count == 0 or values.size() != count:
		return
	values.sort()
	row[prefix + "_p95_ms"] = values[ceili(count * 0.95) - 1] / 1000.0
	row[prefix + "_p99_ms"] = values[ceili(count * 0.99) - 1] / 1000.0
