class_name UnitAIDiagnostic
extends RefCounted
## Offline profiler only: one simulation per process; 0 disables all inner timers.
## Selects a changing deterministic subset so the same unit ids and phases are not repeated.

enum Phase { CLOCK, STATUS, FORMATION, FUGITIVE, MARCH_REPLY, MARCH_MOVE, TARGET, ACTION }

const NAMES: Array[String] = [
	"clock_empty",
	"status",
	"formation",
	"fugitive",
	"march_reply",
	"march_move",
	"target",
	"action"
]

static var stride: int = 0
static var _time := PackedInt64Array()
static var _count := PackedInt64Array()


static func start(every: int) -> void:
	stride = maxi(0, every)
	_time.resize(NAMES.size())
	_time.fill(0)
	_count.resize(NAMES.size())
	_count.fill(0)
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


static func finish() -> Dictionary:
	var result := {}
	if stride > 0:
		for i in NAMES.size():
			result[NAMES[i]] = {
				"calls": _count[i],
				"sum_us": _time[i],
				"mean_us": float(_time[i]) / maxi(1, _count[i]),
			}
	stride = 0
	return result
