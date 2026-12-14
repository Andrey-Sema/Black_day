class_name SiegeTestSource
extends RefCounted
## A stand-in siege owner: step(commands), snapshot() with the layout of NativeSiegeSession,
## and the proposed event queue display_events(generation, after, limit) (SiegeEventStream),
## so the display adapter can be built and tested before the C++ owner publishes the queue.
## Not a simulation: events and notices follow a fixed script, and every event is numbered so
## a test can tell a duplicate or a gap.
##
## Tick t (from 1) emits t % 3 combat events; event i of tick t has amount t * 100 + i.
## Kinds go FIRE, HIT, DIED. Then the notices scheduled for t. Two soldiers walk towards
## each other.

const KINDS: Array[SimEvent.Type] = [SimEvent.Type.FIRE, SimEvent.Type.HIT, SimEvent.Type.DIED]
const SECTION_HP: int = 400

var generation: int
## tick -> [notice kind, section, notice kind, section...] reported explicitly on that tick.
var notices: Dictionary[int, PackedInt64Array] = {}
## Tick on which the defenders win and the owner refuses further steps (0: never).
var finish_at: int = 0
## Owner protocol written into snapshots (tests set another to check the adapter refuses it).
var version: int = 17
## Events the queue keeps; older ones are gone (the adapter must count, not invent, them).
var retain: int = 4096
## Cost counters: snapshots built and events written by display_events().
var snapshots_built: int = 0
var events_read: int = 0

var _tick: int = 0
var _winner: int = -1
var _aborted: bool = false
var _sections := PackedInt64Array()
var _events: Array[SimEvent] = []
var _queue: Array[SiegeDisplayEvent] = []
var _serial: int = 0


func _init(p_generation: int, sections: int = 6) -> void:
	generation = p_generation
	_sections.resize(sections)
	_sections.fill(SECTION_HP)


func step(_commands := PackedInt64Array()) -> bool:
	if _aborted or _winner != -1:
		return false
	_tick += 1
	_events.clear()
	for i in _tick % 3:
		var e := SimEvent.new()
		e.type = KINDS[i]
		e.source_id = 1
		e.source_team = 0
		e.target_id = 2
		e.amount = _tick * 100 + i
		e.from = Vector2(100 + _tick, 200)
		e.to = Vector2(400 - _tick, 200.5)
		e.ranged = e.type == SimEvent.Type.FIRE
		e.critical = i == 1 and _tick % 5 == 0
		e.projectile_kind = UnitDef.Projectile.ARROW if e.ranged else UnitDef.Projectile.NONE
		_events.append(e)
		var item := _queued(SiegeDisplayEvent.Kind.COMBAT)
		item.event = e
	var told: PackedInt64Array = notices.get(_tick, PackedInt64Array())
	for i in range(0, told.size(), 2):
		var item := _queued(SiegeDisplayEvent.Kind.NOTICE)
		item.notice = told[i]
		item.section = told[i + 1]
		if told[i] == SiegeEventStream.BREACH:
			_sections[told[i + 1]] = 0
	if _queue.size() > retain:
		_queue = _queue.slice(_queue.size() - retain)
	if finish_at > 0 and _tick >= finish_at:
		_winner = 0
	return true


func _queued(kind: SiegeDisplayEvent.Kind) -> SiegeDisplayEvent:
	var item := SiegeDisplayEvent.new()
	_serial += 1
	item.kind = kind
	item.generation = generation
	item.tick = _tick
	item.serial = _serial
	_queue.append(item)
	return item


## The proposed owner call: events with serial > [param after], oldest first, at most
## [param limit]. Const; a wrong generation gets an empty array.
func display_events(p_generation: int, after: int, limit: int) -> PackedInt64Array:
	if p_generation != generation or _aborted:
		return PackedInt64Array()
	var first_kept := _serial + 1 if _queue.is_empty() else _queue[0].serial
	var items: Array[SiegeDisplayEvent] = []
	for item in _queue:
		if item.serial > after and items.size() < limit:
			items.append(item)
	events_read += items.size()
	return SiegeEventStream.write(generation, _tick, first_kept, _serial, items)


## Owner failure: later snapshots and event packets are empty, later steps are refused.
func abort() -> void:
	_aborted = true


func snapshot() -> PackedInt64Array:
	if _aborted:
		return PackedInt64Array()
	snapshots_built += 1
	var out := PackedInt64Array(
		[version, generation, _tick, 0, _winner, 0 if _winner == -1 else 2, 0, 0, 0, 100, 0, 0]
	)
	out.append_array(PackedInt64Array([300, 0, _sections.size()]))
	for hp in _sections:
		out.append_array(PackedInt64Array([hp, 0]))
	out.append(2)
	for id: int in [1, 2]:
		var row := PackedInt64Array()
		row.resize(SiegeSnapshotLayout.ACTOR)
		var x := 100.0 + _tick if id == 1 else 400.0 - _tick
		row[0] = id
		row[1] = id - 1
		row[2] = 50
		row[3] = 60
		row[4] = id
		row[5] = _f(x)
		row[6] = _f(200.0)
		row[7] = _f(0.0)
		out.append_array(row)
	out.append_array(PackedInt64Array([0, 0, _events.size()]))
	for e in _events:
		out.append_array(
			PackedInt64Array(
				[
					e.type,
					e.source_id,
					e.source_team,
					e.target_id,
					e.amount,
					_f(e.from.x),
					_f(e.from.y),
					_f(e.to.x),
					_f(e.to.y),
					_f(e.source_z),
					_f(e.target_z),
					int(e.ranged),
					int(e.critical),
					e.projectile_kind
				]
			)
		)
	# Towers, machines, traps, salvos: none (the adapter does not read past the events).
	out.append_array(PackedInt64Array([0, 0, 0, 0]))
	return out


static func _f(value: float) -> int:
	return SiegeSnapshotLayout.bits(value)
