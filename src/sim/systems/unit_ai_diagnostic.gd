class_name UnitAIDiagnostic
extends RefCounted
## Offline profiler only: one simulation per process; 0 disables all inner timers.
## Selects a changing deterministic subset so the same unit ids and phases are not repeated.

enum Phase {
	CLOCK,
	STATUS,
	FORMATION,
	FUGITIVE,
	MARCH_REPLY,
	MARCH_MOVE,
	TARGET,
	ACTION,
	TARGET_REUSE,
	TARGET_PREP,
	TARGET_FOCUS,
	TARGET_SQUAD,
	TARGET_BACKUP,
	TARGET_MELEE,
	GRID_GATHER,
	GRID_NARROW,
}

const NAMES: Array[String] = [
	"clock_empty",
	"status",
	"formation",
	"fugitive",
	"march_reply",
	"march_move",
	"target",
	"action",
	"target_reuse",
	"target_prep",
	"target_focus",
	"target_squad",
	"target_backup",
	"target_melee",
	"grid_gather",
	"grid_narrow",
]

static var stride: int = 0
static var _time := PackedInt64Array()
static var _count := PackedInt64Array()
static var _candidates: int = 0
static var _empty: int = 0
static var _peak: int = 0


static func start(every: int) -> void:
	stride = maxi(0, every)
	_time.resize(NAMES.size())
	_time.fill(0)
	_count.resize(NAMES.size())
	_count.fill(0)
	_candidates = 0
	_empty = 0
	_peak = 0
	if stride > 0:
		for i in 4096:
			var before := Time.get_ticks_usec()
			var after := Time.get_ticks_usec()
			_time[Phase.CLOCK] += after - before
			_count[Phase.CLOCK] += 1


static func sample(tick: int, id: int) -> int:
	if (13 * tick + id) % stride != 0:
		return -1
	return Time.get_ticks_usec()


static func mark(phase: int, since: int) -> int:
	if since < 0:
		return -1
	var now := Time.get_ticks_usec()
	_time[phase] += now - since
	_count[phase] += 1
	# Do not charge the previous category's accumulation to the next one.
	return Time.get_ticks_usec()


static func candidates(n: int) -> void:
	_candidates += n
	_empty += int(n == 0)
	_peak = maxi(_peak, n)


static func finish() -> Dictionary:
	var result := {}
	if stride > 0:
		for i in NAMES.size():
			result[NAMES[i]] = {
				"calls": _count[i],
				"sum_us": _time[i],
				"mean_us": float(_time[i]) / maxi(1, _count[i]),
			}
		result["grid_candidates"] = {
			"sum": _candidates,
			"empty": _empty,
			"peak": _peak,
			"mean": float(_candidates) / maxi(1, _count[Phase.GRID_GATHER]),
		}
	stride = 0
	return result
