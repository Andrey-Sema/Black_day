class_name SiegeDisplay
extends RefCounted
## Display adapter between a siege owner (NativeSiegeSession, or SiegeTestSource until the
## owner publishes its event queue) and Godot's drawing. Off unless a caller creates one:
## nothing in the game does (docs/performance/siege_cpp/DISPLAY_ADAPTER.md).
##
## Two separate channels:
## - the newest finished snapshot, read once per job of ticks (not per tick), only to draw;
## - the owner's event queue (SiegeEventStream): hits, deaths, shots, breaches, captures,
##   tower falls, each with battle, tick and serial. The owner keeps it across ticks, so the
##   producer reads it after a job, from cursor(), however many ticks the job ran.
## publish() takes both at once; take() (once per drawn frame) hands the view the newest
## snapshot and every event since the last take(), in serial order, each exactly once.
##
## A battle is one generation. begin() with a new, larger generation drops everything of the
## old battle at once; packets of any other generation are refused, so an old siege still
## finishing on the worker thread cannot leak events into the new one.

enum Result { ACCEPTED, REPEATED, STALE, REFUSED, CLOSED }

## Oldest one-shot events are dropped past this (a view that stopped taking them).
const MAX_PENDING: int = 8192
const RESULTS: Array[StringName] = [&"accepted", &"repeated", &"stale", &"refused", &"closed"]
const COUNTERS: Array[StringName] = [
	&"lost_events", &"repeated_events", &"overflowed", &"delivered", &"snapshots"
]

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
func begin(generation: int) -> bool:
	_lock.lock()
	var ok := generation > _highest
	if ok:
		_highest = generation
		_open(generation)
	_lock.unlock()
	return ok


## Stops showing the current battle: its snapshot and undelivered events are dropped.
func end() -> void:
	_lock.lock()
	_open(0)
	_lock.unlock()


func current_generation() -> int:
	_lock.lock()
	var value := _generation
	_lock.unlock()
	return value


## Serial of the last event received: the producer asks the owner for events after it.
func cursor() -> int:
	_lock.lock()
	var value := _cursor
	_lock.unlock()
	return value


## Producer side, after a job of ticks: the owner's snapshot() and the display_events()
## packets read from cursor() on. Nothing changes unless the whole publish is accepted.
func publish(snapshot: PackedInt64Array, packets: Array[PackedInt64Array]) -> Result:
	var layout := SiegeSnapshotLayout.read(snapshot)
	var streams: Array[SiegeEventStream] = []
	for packet in packets:
		streams.append(SiegeEventStream.read(packet))
	_lock.lock()
	var result := _check(layout, streams)
	if result == Result.ACCEPTED:
		result = _apply(layout, snapshot, streams)
	_stats[RESULTS[result]] += 1
	_lock.unlock()
	return result


## Consumer side: the newest snapshot and every event not handed out yet, oldest first.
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


## The newest snapshot without consuming events (null before the first one).
func latest() -> SiegeDisplayFrame:
	_lock.lock()
	var frame := _frame
	_lock.unlock()
	return frame


## Publishes by result (accepted, repeated, stale, refused, closed); lost_events (the owner
## no longer kept them), repeated_events (already received, skipped), overflowed, delivered,
## snapshots (accepted newer snapshots).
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


func _check(layout: SiegeSnapshotLayout, streams: Array[SiegeEventStream]) -> Result:
	if _generation == 0:
		return Result.CLOSED
	if not layout.valid:
		return Result.REFUSED
	var stale := layout.generation != _generation
	for stream in streams:
		if not stream.valid:
			return Result.REFUSED
		stale = stale or stream.generation != _generation
		# An event must never run ahead of the snapshot drawn beside it.
		if not stale and stream.tick > layout.tick:
			return Result.REFUSED
	if stale:
		return Result.STALE
	return Result.REPEATED if layout.tick < _last_tick else Result.ACCEPTED


func _apply(
	layout: SiegeSnapshotLayout, snapshot: PackedInt64Array, streams: Array[SiegeEventStream]
) -> Result:
	var added := 0
	for stream in streams:
		if stream.first_kept > _cursor + 1:
			_stats[&"lost_events"] += stream.first_kept - _cursor - 1
			_cursor = stream.first_kept - 1
		for item in stream.events:
			if item.serial <= _cursor:
				_stats[&"repeated_events"] += 1
				continue
			_stats[&"lost_events"] += item.serial - _cursor - 1
			_cursor = item.serial
			_push(item)
			added += 1
	if layout.tick > _last_tick:
		_publish(layout, snapshot)
	elif added == 0:
		return Result.REPEATED
	return Result.ACCEPTED


func _push(item: SiegeDisplayEvent) -> void:
	_pending.append(item)
	if _pending.size() > MAX_PENDING:
		var extra := _pending.size() - MAX_PENDING
		_pending = _pending.slice(extra)
		_stats[&"overflowed"] += extra


func _publish(layout: SiegeSnapshotLayout, snapshot: PackedInt64Array) -> void:
	var shown := SiegeDisplayFrame.new()
	_frames += 1
	_last_tick = layout.tick
	shown.generation = _generation
	shown.tick = layout.tick
	shown.serial = _frames
	shown.winner = layout.winner
	shown.phase = layout.phase
	shown.snapshot = snapshot
	shown.layout = layout
	_frame = shown
	_stats[&"snapshots"] += 1
