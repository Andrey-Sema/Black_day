class_name SiegeDisplay
extends RefCounted
## Display sink for the native siege owner's presentation protocol v1
## (src/sim/siege/siege_publication.gd, docs/performance/siege_cpp/DISPLAY_ADAPTER.md).
## The ordinary scene does not create one; only the opt-in native assault attaches a sink.
##
## The producer is whoever steps the owner, on its own thread, at the end of a job (no thread
## here). It calls publish_stream(publication.state(), publication.pending()) and acknowledges
## the owner's log only when this returns ACCEPTED, or REPEATED with cursor() past the batch
## (SiegeDisplayFeed does exactly that). The consumer (the drawn frame) calls take(): the
## newest state and every message since the last take(), each exactly once, in serial order.
##
## - State frames may be dropped: only the newest is kept for drawing.
## - Messages are never dropped: when the view falls behind by MAX_PENDING, a batch is refused
##   and stays unacknowledged in the owner, which holds it (and stops stepping if its own
##   queue fills) instead of losing it.
## - A batch repeated before acknowledgement (or a repeated publish) adds nothing.
## - A battle is one generation. begin() with a new, larger generation drops everything of the
##   old battle at once; packets of another generation are STALE.

enum Result { ACCEPTED, REPEATED, STALE, REFUSED, CLOSED }

const VERSION: int = 1
const MAX_PENDING: int = 32768
const RESULTS: Array[StringName] = [&"accepted", &"repeated", &"stale", &"refused", &"closed"]
const COUNTERS: Array[StringName] = [&"repeated_events", &"backpressure", &"delivered", &"states"]

var _lock := Mutex.new()
var _generation: int = 0
var _highest: int = 0
var _last_tick: int = -1
var _cursor: int = 0
var _frames: int = 0
var _frame: SiegeDisplayFrame
var _taken: int = 0
var _pending: Array[SiegeDisplayEvent] = []
var _stats: Dictionary[StringName, int] = {}


func _init() -> void:
	for key in RESULTS + COUNTERS:
		_stats[key] = 0


## Starts showing battle [param generation]. False (nothing changes) unless it is larger
## than every generation begun before: a reused number could let an old battle's packets in.
## An already-verified replay may start at its acknowledged cursor, with no old visuals.
func begin(generation: int, after: int = 0, at_tick: int = -1) -> bool:
	_lock.lock()
	var ok := (
		generation > _highest and after >= 0 and at_tick >= -1 and (after == 0 or at_tick >= 0)
	)
	if ok:
		_highest = generation
		_open(generation)
		_cursor = after
		_last_tick = at_tick
	_lock.unlock()
	return ok


## Stops showing the current battle: its state and undelivered messages are dropped.
func end() -> void:
	_lock.lock()
	_open(0)
	_lock.unlock()


func current_generation() -> int:
	_lock.lock()
	var value := _generation
	_lock.unlock()
	return value


## Serial of the last message accepted (the owner may acknowledge through it).
func cursor() -> int:
	_lock.lock()
	var value := _cursor
	_lock.unlock()
	return value


## Producer side: [param state] is SiegePublication.state(), [param batch] its pending().
## Nothing changes unless the whole publish is accepted.
func publish_stream(state: Dictionary, batch: Dictionary) -> Result:
	_lock.lock()
	var result := _check(state, batch)
	if result == Result.ACCEPTED:
		result = _apply(state, batch)
	_stats[RESULTS[result]] += 1
	_lock.unlock()
	return result


## Consumer side: the newest state and every message not handed out yet, oldest first.
func take() -> SiegeDisplayUpdate:
	var update := SiegeDisplayUpdate.new()
	_lock.lock()
	update.frame = _frame
	update.fresh = _frame != null and _frame.serial != _taken
	if _frame != null:
		_taken = _frame.serial
	update.events = _pending
	_pending = []
	_stats[&"delivered"] += update.events.size()
	_lock.unlock()
	return update


## The newest state without consuming messages (null before the first one).
func latest() -> SiegeDisplayFrame:
	_lock.lock()
	var frame := _frame
	_lock.unlock()
	return frame


## Publishes by result; repeated_events (already accepted, skipped), backpressure (batches
## refused because the view fell behind), delivered (messages taken), states (newer states).
func stats() -> Dictionary[StringName, int]:
	_lock.lock()
	var copy := _stats.duplicate()
	_lock.unlock()
	return copy


func _open(generation: int) -> void:
	_generation = generation
	_last_tick = -1
	_cursor = 0
	_frames = 0
	_frame = null
	_taken = 0
	_pending = []


func _check(state: Dictionary, batch: Dictionary) -> Result:
	if _generation == 0:
		return Result.CLOSED
	if state.get("generation") != _generation or batch.get("generation") != _generation:
		return Result.STALE
	# A gap after the cursor would be messages lost; an older state would go back in time.
	if not _well_formed(state, batch) or (batch.after as int) > _cursor:
		return Result.REFUSED
	var fresh: int = batch.through - _cursor
	var tick: int = state.tick
	if fresh <= 0 and tick <= _last_tick:
		return Result.REPEATED
	if tick < _last_tick or (fresh > 0 and _pending.size() + fresh > MAX_PENDING):
		_stats[&"backpressure"] += int(tick >= _last_tick)
		return Result.REFUSED
	return Result.ACCEPTED


static func _well_formed(state: Dictionary, batch: Dictionary) -> bool:
	if (
		state.get("version") != VERSION
		or batch.get("version") != VERSION
		or not state.get("tick") is int
		or batch.get("tick") != state.tick
		or batch.get("through") != state.get("through")
		or not batch.get("after") is int
		or not batch.get("order") is Array
		or not batch.get("events") is Array
	):
		return false
	var order: Array = batch.order
	if batch.through != (batch.after as int) + order.size():
		return false
	return _valid_order(order, batch.events as Array, batch.after as int, state.tick as int)


static func _valid_order(order: Array, events: Array, after: int, tick: int) -> bool:
	var serial := after
	var used := 0
	var previous := 0
	for entry: Variant in order:
		if not entry is Array or (entry as Array).size() < 4:
			return false
		var row: Array = entry
		serial += 1
		if row[0] != serial or not row[1] is int or row[1] < previous or row[1] > tick:
			return false
		previous = row[1]
		if row[2] == &"combat":
			if row[3] != used or used >= events.size() or not events[used] is SimEvent:
				return false
			used += 1
		elif row[2] != &"notice" or row.size() != 5:
			return false
	return used == events.size()


func _apply(state: Dictionary, batch: Dictionary) -> Result:
	var events: Array = batch.events
	for entry: Array in batch.order as Array:
		if (entry[0] as int) <= _cursor:
			_stats[&"repeated_events"] += 1
			continue
		var item := SiegeDisplayEvent.new()
		item.generation = _generation
		item.serial = entry[0]
		item.tick = entry[1]
		if entry[2] == &"combat":
			item.event = events[entry[3]]
		else:
			item.kind = SiegeDisplayEvent.Kind.NOTICE
			item.notice = entry[3]
			item.section = entry[4]
		_pending.append(item)
	_cursor = maxi(_cursor, batch.through as int)
	if (state.tick as int) > _last_tick:
		var shown := SiegeDisplayFrame.new()
		_frames += 1
		_last_tick = state.tick
		shown.generation = _generation
		shown.tick = state.tick
		shown.serial = _frames
		shown.through = batch.through
		shown.winner = state.get("winner", -1)
		# A read-only copy: a frame drawn again (or kept) can never be changed by anyone.
		# Shallow is enough: the protocol's arrays are detached values.
		var copy := state.duplicate()
		copy.make_read_only()
		shown.presentation = copy
		_frame = shown
		_stats[&"states"] += 1
	return Result.ACCEPTED
