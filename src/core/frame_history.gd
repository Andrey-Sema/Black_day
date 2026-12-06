class_name FrameHistory
extends RefCounted
## Bounded real-time frame diagnostics. Independent of the simulation, UI and time scale.

const BUCKET_USEC: int = 1_000_000
const HISTORY_USEC: int = 30 * BUCKET_USEC

var _start_usec: int = -1
var _last_usec: int = -1
var _frames: int = 0
var _longest_usec: int = 0
var _samples: Array[Dictionary] = []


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


## The latest incomplete bucket is not reported as a comparable FPS sample.
func snapshot(now_usec: int) -> Dictionary:
	var samples: Array[Dictionary] = []
	var total_frames: int = 0
	var total_usec: int = 0
	var lowest: float = INF
	var highest: float = 0.0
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
		(
			samples
			. append(
				{
					"seconds_ago": age / float(BUCKET_USEC),
					"duration_ms": elapsed / 1000.0,
					"frames": frames,
					"fps": snappedf(fps, 0.01),
					"max_frame_ms": sample["max_frame_ms"],
				}
			)
		)
	var result := {"window_seconds": 30, "samples": samples}
	if not samples.is_empty():
		result["average_fps"] = snappedf(total_frames * float(BUCKET_USEC) / total_usec, 0.01)
		result["min_sample_fps"] = snappedf(lowest, 0.01)
		result["max_sample_fps"] = snappedf(highest, 0.01)
	return result
