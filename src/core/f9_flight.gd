class_name F9Flight
extends RefCounted
## Local, bounded, in-game flight recorder. All times share Godot's monotonic clock.

const BEFORE: int = 120_000_000
const AFTER: int = 15_000_000
const FRAMES: int = 65536
const EVENTS: int = 8192
const ENCODE_BUDGET: int = 700 * 1024
const COLUMNS: Array[String] = [
	"end_relative_us",
	"frame_us",
	"generation",
	"day",
	"tick",
	"held",
	"camera_x_px",
	"camera_y_px",
	"zoom_x1000",
	"units",
	"drawn_units",
	"draw_calls_latest",
	"process_us",
	"to_pre_draw_us",
	"draw_signal_span_us",
	"after_draw_us",
	"viewport_cpu_latest_us",
	"viewport_gpu_latest_us",
	"ground_cpu_latest_us",
	"ground_gpu_latest_us",
	"job_ticks",
	"job_us",
	"job_ticks_us",
	"job_handover_us",
	"native_live",
	"collect_review_us",
	"campaign_us",
	"hud_us",
	"terrain_us",
	"sprites_us",
	"feedback_us",
	"held_process_us",
	"landscape_cpu_us",
	"ground_prepare_cpu_us",
]
const WIDTH: int = 34

var trigger_us: int = -1
var wall_time_unix_s: float = 0.0
var _frames := PackedInt64Array()
var _events: Array[Array] = []
var _frame_capacity: int = FRAMES
var _n_frames: int = 0
var _n_events: int = 0


func _init(allocate: bool = true) -> void:
	if not allocate:
		return
	_frame_capacity = 8192 if OS.has_feature("mobile") else FRAMES
	_frames.resize(_frame_capacity * WIDTH)
	_events.resize(EVENTS)


func arm(at_usec: int, unix_s: float) -> bool:
	if trigger_us >= 0:
		return false
	trigger_us = at_usec
	wall_time_unix_s = unix_s
	return true


func due(now: int) -> bool:
	return trigger_us >= 0 and now >= trigger_us + AFTER


func frame(row: PackedInt64Array) -> void:
	assert(row.size() == WIDTH)
	var at := (_n_frames % _frame_capacity) * WIDTH
	for index in WIDTH:
		_frames[at + index] = row[index]
	_n_frames += 1


func event(at_usec: int, generation: int, tick: int, kind: String, fields: Dictionary) -> void:
	_events[_n_events % EVENTS] = [at_usec, generation, tick, kind, fields]
	_n_events += 1


## Worker's copy has its own packed storage. Immutable event rows are shared, but
## the active ring replaces entire slots; no worker sees the game's live state.
func detach_for_export() -> F9Flight:
	assert(trigger_us >= 0)
	var frozen := F9Flight.new(false)
	frozen.trigger_us = trigger_us
	frozen.wall_time_unix_s = wall_time_unix_s
	frozen._frame_capacity = _frame_capacity
	frozen._frames = _frames.duplicate()
	frozen._events = _events.duplicate()
	frozen._n_frames = _n_frames
	frozen._n_events = _n_events
	trigger_us = -1
	return frozen


func finish(now: int) -> Dictionary:
	if trigger_us < 0:
		return {}
	var start := trigger_us - BEFORE
	var end := mini(trigger_us + AFTER, now)
	var first_frame := maxi(0, _n_frames - _frame_capacity)
	var first_event := maxi(0, _n_events - EVENTS)
	var frames_truncated := (
		first_frame > 0 and _frames[(first_frame % _frame_capacity) * WIDTH] > start
	)
	var events_truncated := first_event > 0 and (_events[first_event % EVENTS][0] as int) > start
	var frames: Array[Array] = []
	var events: Array[Array] = []
	var durations := PackedInt64Array()
	var worst: Array[Array] = []
	var seen_render := 0
	var seen_gpu := 0
	var late := 0
	var frame_sum := 0
	for index in range(first_frame, _n_frames):
		var at := (index % _frame_capacity) * WIDTH
		if _frames[at] < start or _frames[at] > end:
			continue
		var row := Array(_frames.slice(at, at + WIDTH))
		row[0] = (row[0] as int) - trigger_us
		frames.append(row)
		var duration := row[1] as int
		durations.append(duration)
		frame_sum += duration
		late += int(duration > 33_333)
		seen_render += int((row[14] as int) >= 0)
		seen_gpu += int((row[17] as int) >= 0)
		if worst.size() < 5 or duration > (worst.back()[1] as int):
			worst.append(row)
			worst.sort_custom(
				func(a: Array, b: Array) -> bool: return (a[1] as int) > (b[1] as int)
			)
			if worst.size() > 5:
				worst.pop_back()
	for index in range(first_event, _n_events):
		var row := _events[index % EVENTS]
		var at := row[0] as int
		if at >= start and at <= end:
			events.append([at - trigger_us, row[1], row[2], row[3], row[4]])
	durations.sort()
	var slowest: Array[Dictionary] = []
	for row in worst:
		var detail := {}
		for i in COLUMNS.size():
			detail[COLUMNS[i]] = row[i]
		for i in range(11, 20):
			var key := COLUMNS[i]
			if (detail[key] as int) < 0:
				detail[key] = null
		slowest.append(detail)
	var frame_stride := 1
	var event_stride := 1
	var packed := _encode(frames, events, frame_stride, event_stride)
	# Bound the attachment even on a pathological input stream. Preserve slow frames
	# and semantic actions as far as the budget allows. State any thinning explicitly.
	while packed.size() > ENCODE_BUDGET:
		if frame_stride <= maxi(1, frames.size()):
			frame_stride *= 2
		elif event_stride <= maxi(1, events.size()):
			event_stride *= 2
		else:
			break
		packed = _encode(frames, events, frame_stride, event_stride)
	var result := {
		"schema": 1,
		"requested_before_us": BEFORE,
		"requested_after_us": AFTER,
		"trigger_monotonic_us": trigger_us,
		"trigger_unix_s": wall_time_unix_s,
		"actual_after_us": end - trigger_us,
		"post_complete": due(now),
		"frame_count": frames.size(),
		"event_count": events.size(),
		"frame_ring_clipped": frames_truncated,
		"event_ring_clipped": events_truncated,
		"first_frame_end_relative_us": null if frames.is_empty() else frames.front()[0],
		"render_signal_frames": seen_render,
		"gpu_timing_frames": seen_gpu,
		"frames_over_33ms": late,
		"avg_fps_from_intervals":
		null if frame_sum <= 0 else 1_000_000.0 * durations.size() / frame_sum,
		"p95_frame_us": _percentile(durations, 0.95),
		"p99_frame_us": _percentile(durations, 0.99),
		"frame_columns": COLUMNS,
		"event_columns": ["relative_us", "generation", "tick", "type", "details"],
		"worst_frames": worst,
		"slowest_frames_readable": slowest,
		"frame_stride": frame_stride,
		"event_stride": event_stride,
		"payload_encoding": "base64+gzip+json",
		"payload": Marshalls.raw_to_base64(packed),
	}
	trigger_us = -1
	return result


static func _percentile(values: PackedInt64Array, fraction: float) -> Variant:
	if values.is_empty():
		return null
	return values[mini(values.size() - 1, ceili(values.size() * fraction) - 1)]


static func _encode(
	frames: Array[Array], events: Array[Array], frame_stride: int, event_stride: int
) -> PackedByteArray:
	var kept_frames: Array[Array] = []
	var kept_events: Array[Array] = []
	for index in frames.size():
		if index % frame_stride == 0 or (frames[index][1] as int) > 33_333:
			kept_frames.append(frames[index])
	for index in events.size():
		if index % event_stride == 0:
			kept_events.append(events[index])
	var payload := {"frames": kept_frames, "events": kept_events}
	return JSON.stringify(payload, "", false).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
