extends RefCounted
## Sparse render-thread measurements for a persistent root Window viewport.
## Main owns scheduling, generations and the inbox. The render task owns its payload until
## deferring delivery to main. No scene, world or mutable scheduling state crosses the boundary.

const INTERVAL_USEC: int = 200_000
const MAX_SAMPLE_AGE_USEC: int = 1_000_000


class Sample:
	var read_usec: int
	var cpu_ms: float
	var gpu_ms: float
	var draw_calls: int

	func _init(at_usec: int, cpu: float, gpu: float, calls: int) -> void:
		read_usec = at_usec
		cpu_ms = cpu if is_finite(cpu) and cpu > 0.0 else -1.0
		gpu_ms = gpu if is_finite(gpu) and gpu > 0.0 else -1.0
		draw_calls = calls


var _viewport: RID
var _enqueue: Callable
var _read: Callable
var _generation: int = 0
var _active: bool = true
var _in_flight: bool = false
var _next_usec: int = 0
var _inbox: Sample
var _latest: Sample


func _init(viewport: RID, enqueue: Callable = Callable(), read: Callable = Callable()) -> void:
	_viewport = viewport
	_enqueue = enqueue if enqueue.is_valid() else RenderingServer.call_on_render_thread
	_read = read if read.is_valid() else _read_viewport


## Call from main before submitting a draw. At most one outstanding command or deferred receipt;
## skipped periods don't generate spare work after a stall.
func request(now_usec: int) -> void:
	if not _active or not _viewport.is_valid() or _in_flight or now_usec < _next_usec:
		return
	_in_flight = true
	_next_usec = now_usec + INTERVAL_USEC
	var keep_alive := self
	var generation := _generation
	var viewport := _viewport
	var read := _read
	_enqueue.call(
		func() -> void:
			var sample: Sample = read.call(viewport)
			var deliver := func() -> void: keep_alive._receive(generation, sample)
			deliver.call_deferred()
	)


## Both called only on main. Reset doesn't free a slot that a previous request still owns.
func reset() -> void:
	_generation += 1
	_inbox = null
	_latest = null


func close() -> void:
	_active = false
	reset()


func take(now_usec: int) -> Sample:
	var sample := _inbox
	_inbox = null
	return sample if _fresh(sample, now_usec) else null


func info(now_usec: int) -> Dictionary:
	var fresh := _fresh(_latest, now_usec)
	return {
		"source": "render_thread_sampled",
		"viewport": "root" if _viewport.is_valid() else "unavailable",
		"interval_ms": INTERVAL_USEC / 1000.0,
		"scope_generation": _generation,
		"attribution": "latest_available_not_frame_matched",
		"ground_sampled": false,
		"latest_read_age_ms": (now_usec - _latest.read_usec) / 1000.0 if fresh else null,
		"latest_draw_calls": _latest.draw_calls if fresh and _latest.draw_calls >= 0 else null,
	}


func _receive(generation: int, sample: Sample) -> void:
	_in_flight = false
	if _active and generation == _generation:
		_inbox = sample
		_latest = sample


static func _fresh(sample: Sample, now_usec: int) -> bool:
	return (
		sample != null
		and now_usec >= sample.read_usec
		and now_usec - sample.read_usec <= MAX_SAMPLE_AGE_USEC
	)


static func _read_viewport(viewport: RID) -> Sample:
	# This callback already runs on the rendering server's thread, so these getters don't
	# block main. GPU readings may not exist or may refer to an older rendering query.
	return Sample.new(
		Time.get_ticks_usec(),
		RenderingServer.viewport_get_measured_render_time_cpu(viewport),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport),
		int(
			RenderingServer.get_rendering_info(
				RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
			)
		)
	)
