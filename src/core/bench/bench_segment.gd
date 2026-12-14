class_name BenchSegment
extends RefCounted
## One window of a benchmark run: every frame interval (post-draw to post-draw) and the time of
## every SimWorld.step that finished in it. The numbers are summed here, per run; pooling runs
## is left to tools/bench/compare.py, which reads the raw frames.

## Segment kinds: measured battle, day change (also measured), and the rest (not compared).
const BATTLE: String = "battle"
const CHANGE: String = "day_change"
const OTHER: String = "other"

var name: String = ""
var kind: String = OTHER
var speed: float = 1.0
var frames := PackedInt64Array()  ## usec per frame
var held := PackedByteArray()  ## 1 when the frame drew without the world (job still running)
var ticks := PackedInt64Array()  ## usec per SimWorld.step
var dropped_ticks: int = 0
var start_tick: int = -1
var end_tick: int = -1
var worlds: int = 0  ## worlds seen (a day change builds a new one)
## Anything else worth a column: checksum, phase change, switch time, the simulation path.
var notes: Dictionary = {}


func _init(segment_name: String, segment_kind: String, time_scale: float) -> void:
	name = segment_name
	kind = segment_kind
	speed = time_scale


func add_frame(usec: int, was_held: bool) -> void:
	frames.append(maxi(1, usec))
	held.append(1 if was_held else 0)


func add_ticks(steps: PackedInt64Array) -> void:
	ticks.append_array(steps)


func seconds() -> float:
	var total := 0
	for usec in frames:
		total += usec
	return total / 1_000_000.0


## Nearest-rank percentile of sorted values.
static func percentile(sorted: PackedFloat64Array, ratio: float) -> float:
	if sorted.is_empty():
		return 0.0
	return sorted[clampi(ceili(sorted.size() * ratio) - 1, 0, sorted.size() - 1)]


## Frame rate over the slowest [param share] of frames (at least one): 1% low for 0.01.
static func low_fps(sorted_ms: PackedFloat64Array, share: float) -> float:
	if sorted_ms.is_empty():
		return 0.0
	var count := maxi(1, ceili(sorted_ms.size() * share))
	var tail := 0.0
	for i in range(sorted_ms.size() - count, sorted_ms.size()):
		tail += sorted_ms[i]
	return 1000.0 * count / tail


static func to_ms(usec: PackedInt64Array) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	out.resize(usec.size())
	for i in usec.size():
		out[i] = usec[i] / 1000.0
	out.sort()
	return out


func summary() -> Dictionary:
	var ms := to_ms(frames)
	var tick_ms := to_ms(ticks)
	var span := seconds()
	var held_frames := 0
	for flag in held:
		held_frames += flag
	var over_33 := 0
	var over_100 := 0
	var total_ms := 0.0
	for value in ms:
		total_ms += value
		over_33 += 1 if value > 1000.0 / 30.0 else 0
		over_100 += 1 if value > 100.0 else 0
	var tick_total := 0.0
	for value in tick_ms:
		tick_total += value
	var row := {
		"segment": name,
		"kind": kind,
		"speed": speed,
		"seconds": snappedf(span, 0.001),
		"frames": ms.size(),
		"fps": snappedf(1000.0 * ms.size() / total_ms, 0.01) if total_ms > 0.0 else 0.0,
		"fps_1pct_low": snappedf(low_fps(ms, 0.01), 0.01),
		"frame_p50_ms": snappedf(percentile(ms, 0.50), 0.001),
		"frame_p95_ms": snappedf(percentile(ms, 0.95), 0.001),
		"frame_p99_ms": snappedf(percentile(ms, 0.99), 0.001),
		"frame_max_ms": snappedf(ms[ms.size() - 1] if not ms.is_empty() else 0.0, 0.001),
		"frames_over_33ms": over_33,
		"frames_over_100ms": over_100,
		"held_frames": held_frames,
		"ticks": tick_ms.size(),
		"tps": snappedf(tick_ms.size() / span, 0.01) if span > 0.0 else 0.0,
		"tick_mean_ms":
		snappedf(tick_total / tick_ms.size(), 0.001) if not tick_ms.is_empty() else 0.0,
		"tick_p50_ms": snappedf(percentile(tick_ms, 0.50), 0.001),
		"tick_p95_ms": snappedf(percentile(tick_ms, 0.95), 0.001),
		"tick_p99_ms": snappedf(percentile(tick_ms, 0.99), 0.001),
		"tick_max_ms":
		snappedf(tick_ms[tick_ms.size() - 1] if not tick_ms.is_empty() else 0.0, 0.001),
		"dropped_ticks": dropped_ticks,
		"start_tick": start_tick,
		"end_tick": end_tick,
		"worlds": worlds,
	}
	row.merge(notes)
	return row
