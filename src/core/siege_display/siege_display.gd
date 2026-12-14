class_name SiegeDisplay
extends RefCounted
## Display adapter between a siege owner (NativeSiegeSession via SiegeSession, or
## SiegeTestSource) and Godot's drawing. Off unless a caller creates one: nothing in the game
## does yet (docs/performance/siege_cpp/DISPLAY_ADAPTER.md).
##
## Producer (the thread that steps the owner): after EVERY step, publish(owner.frame()).
## The owner keeps only the last tick's events, so a step that is not published loses its
## events; the adapter counts such gaps instead of guessing.
## Consumer (the main thread, once per drawn frame): take() returns the newest snapshot and all
## one-shot events since the last take(), in order, each exactly once. latest() only peeks.
##
## A battle is one generation. begin() with a new, larger generation drops everything of the
## old battle at once; frames of any other generation are refused, so an old siege still
## finishing a step on the worker thread cannot leak events into the new one.

enum Result { ACCEPTED, REPEATED, STALE, REFUSED, CLOSED }

## Oldest one-shot events are dropped past this (a view that stopped taking them).
const MAX_PENDING: int = 8192
const RESULTS: Array[StringName] = [&"accepted", &"repeated", &"stale", &"refused", &"closed"]

var _lock := Mutex.new()
var _generation: int = 0
var _highest: int = 0
var _last_tick: int = -1
var _events_seen: int = 0
var _serial: int = 0
var _frames: int = 0
var _frame: SiegeDisplayFrame
var _taken: int = 0
var _sections := PackedInt64Array()
var _pending: Array[SiegeDisplayEvent] = []
var _stats: Dictionary[StringName, int] = {}


func _init() -> void:
	_reset_stats()


## Starts showing battle [param generation]. False (nothing changes) unless it is larger
## than every generation begun before: a reused number could let an old battle's frames in.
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


## Producer side: [param frame] is NativeSiegeSession.frame() (or SiegeTestSource.frame()).
func publish(frame: Dictionary) -> Result:
	_lock.lock()
	var result := _accept(frame)
	_stats[_result_name(result)] += 1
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


## Counters since the adapter was made: accepted, repeated, stale, refused, closed frames;
## gap_ticks (steps never published), lost_events (their events), mismatched (a frame whose
## event count disagrees with the owner's running total), overflowed, delivered.
func stats() -> Dictionary[StringName, int]:
	_lock.lock()
	var copy := _stats.duplicate()
	_lock.unlock()
	return copy


func _open(generation: int) -> void:
	_generation = generation
	_last_tick = -1
	_events_seen = 0
	_serial = 0
	_frames = 0
	_frame = null
	_taken = 0
	_sections = PackedInt64Array()
	_pending = []


func _accept(frame: Dictionary) -> Result:
	if _generation == 0:
		return Result.CLOSED
	var generation: int = DataConvert.to_int(frame.get("generation", 0))
	if generation != _generation:
		return Result.STALE
	var tick: int = DataConvert.to_int(frame.get("tick", -1))
	if tick <= _last_tick:
		return Result.REPEATED
	var data: Variant = frame.get("snapshot")
	if DataConvert.to_bool(frame.get("aborted", false)) or not data is PackedInt64Array:
		return Result.REFUSED
	var snapshot: PackedInt64Array = data
	var layout := SiegeSnapshotLayout.read(snapshot)
	if (
		not layout.valid
		or layout.generation != generation
		or layout.tick != tick
		or not layout.events_known()
	):
		return Result.REFUSED
	_append(layout, DataConvert.to_int(frame.get("events", _events_seen)))
	_publish(layout, snapshot, DataConvert.to_int(frame.get("snapshot_hash", 0)))
	return Result.ACCEPTED


func _append(layout: SiegeSnapshotLayout, total: int) -> void:
	var combat := layout.events()
	var gap := maxi(0, layout.tick - maxi(_last_tick, 0) - 1)
	var arrived := total - _events_seen
	if gap > 0:
		_stats[&"gap_ticks"] += gap
		_stats[&"lost_events"] += maxi(0, arrived - combat.size())
	elif arrived != combat.size():
		_stats[&"mismatched"] += 1
	_events_seen = total
	_last_tick = layout.tick
	for e in combat:
		_push(SiegeDisplayEvent.Kind.COMBAT, layout.tick, e, -1)
	# Breaches: a section that had health in the previous accepted snapshot and has none now.
	# The first snapshot of a battle only sets the baseline (a wall already down is not news).
	var known := _sections.size() == layout.section_hp.size()
	for i in layout.section_hp.size():
		if known and _sections[i] > 0 and layout.section_hp[i] <= 0:
			_push(SiegeDisplayEvent.Kind.BREACH, layout.tick, null, i)
	_sections = layout.section_hp


func _push(kind: SiegeDisplayEvent.Kind, tick: int, e: SimEvent, section: int) -> void:
	var item := SiegeDisplayEvent.new()
	_serial += 1
	item.kind = kind
	item.generation = _generation
	item.tick = tick
	item.serial = _serial
	item.event = e
	item.section = section
	_pending.append(item)
	if _pending.size() > MAX_PENDING:
		var extra := _pending.size() - MAX_PENDING
		_pending = _pending.slice(extra)
		_stats[&"overflowed"] += extra


func _publish(layout: SiegeSnapshotLayout, snapshot: PackedInt64Array, hash_value: int) -> void:
	var shown := SiegeDisplayFrame.new()
	_frames += 1
	shown.generation = _generation
	shown.tick = layout.tick
	shown.serial = _frames
	shown.winner = layout.winner
	shown.phase = layout.phase
	shown.snapshot = snapshot
	shown.snapshot_hash = hash_value
	shown.layout = layout
	_frame = shown


func _reset_stats() -> void:
	for key: StringName in [
		&"accepted",
		&"repeated",
		&"stale",
		&"refused",
		&"closed",
		&"gap_ticks",
		&"lost_events",
		&"mismatched",
		&"overflowed",
		&"delivered"
	]:
		_stats[key] = 0


static func _result_name(result: Result) -> StringName:
	return RESULTS[result]
