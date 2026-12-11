class_name FrameHistory
extends RefCounted
## Bounded real-time frame diagnostics. Independent of the simulation, UI and time scale.
## Each one-second sample also says where the time went: the render time the engine measured
## on the CPU and the GPU, and the simulation ticks run on the worker thread with their cost.
## Comparing them shows whether a slow phone is held up by drawing (GPU), by the main thread,
## or by the battle itself (fewer ticks per second than the battle's rate).

const BUCKET_USEC: int = 1_000_000
const HISTORY_USEC: int = 30 * BUCKET_USEC
## Costs added up over the reported window; the *_max_ms costs take the largest instead.
const SUMS: Array[String] = ["render_frames", "render_cpu_ms", "render_gpu_ms", "ticks", "tick_ms"]
const LARGEST: Array[String] = ["render_gpu_max_ms", "tick_max_ms"]

var _start_usec: int = -1
var _last_usec: int = -1
var _frames: int = 0
var _longest_usec: int = 0
var _samples: Array[Dictionary] = []
var _render_frames: int = 0
var _render_cpu_ms: float = 0.0
var _render_gpu_ms: float = 0.0
var _render_gpu_max_ms: float = 0.0
var _ticks: int = 0
var _tick_ms: float = 0.0
var _tick_max_ms: float = 0.0
var _jobs_seen: int = 0


func observe(now_usec: int) -> void:
	if _last_usec < 0:
		_start_usec = now_usec
		_last_usec = now_usec
		return
	if now_usec <= _last_usec:
		return
	_longest_usec = maxi(_longest_usec, now_usec - _last_usec)
	_last_usec = now_usec
	_frames += 1
	var duration := now_usec - _start_usec
	if duration < BUCKET_USEC:
		return
	(
		_samples
		. append(
			{
				"end_usec": now_usec,
				"duration_usec": duration,
				"frames": _frames,
				"max_frame_ms": _longest_usec / 1000.0,
				"render_frames": _render_frames,
				"render_cpu_ms": _render_cpu_ms,
				"render_gpu_ms": _render_gpu_ms,
				"render_gpu_max_ms": _render_gpu_max_ms,
				"ticks": _ticks,
				"tick_ms": _tick_ms,
				"tick_max_ms": _tick_max_ms,
			}
		)
	)
	while (
		not _samples.is_empty()
		and now_usec - DataConvert.to_int(_samples[0]["end_usec"]) >= HISTORY_USEC
	):
		_samples.pop_front()
	_start_usec = now_usec
	_frames = 0
	_longest_usec = 0
	_render_frames = 0
	_render_cpu_ms = 0.0
	_render_gpu_ms = 0.0
	_render_gpu_max_ms = 0.0
	_ticks = 0
	_tick_ms = 0.0
	_tick_max_ms = 0.0


## The render time the engine measured for a recent frame of [param viewport]; needs
## RenderingServer.viewport_set_measure_render_time. A renderer without GPU timers reports 0.
func observe_render(viewport: RID) -> void:
	observe_render_times(
		RenderingServer.viewport_get_measured_render_time_cpu(viewport),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport)
	)


func observe_render_times(cpu_ms: float, gpu_ms: float) -> void:
	if cpu_ms <= 0.0 and gpu_ms <= 0.0:
		return
	_render_frames += 1
	_render_cpu_ms += maxf(cpu_ms, 0.0)
	_render_gpu_ms += maxf(gpu_ms, 0.0)
	_render_gpu_max_ms = maxf(_render_gpu_max_ms, gpu_ms)


## Counts the job [param runner] finished last, once (call after SimRunner.collect()).
func observe_runner(runner: SimRunner) -> void:
	if runner.jobs == _jobs_seen:
		return
	_jobs_seen = runner.jobs
	observe_job(runner.last_tick_count, runner.last_job_usec)


func observe_job(ticks: int, usec: int) -> void:
	if ticks <= 0:
		return
	_ticks += ticks
	_tick_ms += usec / 1000.0
	_tick_max_ms = maxf(_tick_max_ms, usec / 1000.0 / ticks)


## The latest incomplete bucket is not reported as a comparable FPS sample.
func snapshot(now_usec: int) -> Dictionary:
	var samples: Array[Dictionary] = []
	var total_frames: int = 0
	var total_usec: int = 0
	var lowest: float = INF
	var highest: float = 0.0
	var totals := {}
	for sample in _samples:
		var age := now_usec - DataConvert.to_int(sample["end_usec"])
		if age < 0 or age >= HISTORY_USEC:
			continue
		var elapsed := DataConvert.to_int(sample["duration_usec"])
		var frames := DataConvert.to_int(sample["frames"])
		var fps := frames * float(BUCKET_USEC) / elapsed
		total_frames += frames
		total_usec += elapsed
		lowest = minf(lowest, fps)
		highest = maxf(highest, fps)
		var row := {
			"seconds_ago": age / float(BUCKET_USEC),
			"duration_ms": elapsed / 1000.0,
			"frames": frames,
			"fps": snappedf(fps, 0.01),
			"max_frame_ms": sample["max_frame_ms"],
		}
		for key: String in SUMS:
			totals[key] = DataConvert.to_float(totals.get(key, 0.0)) + _number(sample, key)
		for key: String in LARGEST:
			totals[key] = maxf(DataConvert.to_float(totals.get(key, 0.0)), _number(sample, key))
		_costs(row, sample, elapsed)
		samples.append(row)
	var result := {"window_seconds": 30, "samples": samples}
	if not samples.is_empty():
		result["average_fps"] = snappedf(total_frames * float(BUCKET_USEC) / total_usec, 0.01)
		result["min_sample_fps"] = snappedf(lowest, 0.01)
		result["max_sample_fps"] = snappedf(highest, 0.01)
		_costs(result, totals, total_usec)
	return result


## Average render CPU/GPU ms per measured frame, ticks per second and average ms per tick.
## A cost nobody measured stays out of the report instead of reading as zero.
static func _costs(into: Dictionary, sums: Dictionary, elapsed_usec: int) -> void:
	var frames := roundi(_number(sums, "render_frames"))
	if frames > 0:
		var cpu := _number(sums, "render_cpu_ms")
		var gpu := _number(sums, "render_gpu_ms")
		into["render_cpu_ms"] = snappedf(cpu / frames, 0.01)
		if gpu > 0.0:
			into["render_gpu_ms"] = snappedf(gpu / frames, 0.01)
			if sums.has("render_gpu_max_ms"):
				into["render_gpu_max_ms"] = snappedf(_number(sums, "render_gpu_max_ms"), 0.01)
	var ticks := roundi(_number(sums, "ticks"))
	if ticks > 0 and elapsed_usec > 0:
		into["ticks_per_second"] = snappedf(ticks * float(BUCKET_USEC) / elapsed_usec, 0.01)
		into["tick_ms"] = snappedf(_number(sums, "tick_ms") / ticks, 0.01)
		if sums.has("tick_max_ms"):
			into["tick_max_ms"] = snappedf(_number(sums, "tick_max_ms"), 0.01)


static func _number(values: Dictionary, key: String) -> float:
	return DataConvert.to_float(values.get(key, 0.0))
