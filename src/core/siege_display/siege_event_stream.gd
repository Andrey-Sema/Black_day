class_name SiegeEventStream
extends RefCounted
## Reads one packet of the owner's display event queue (display stream v1, proposed to the
## owner's authors in docs/performance/siege_cpp/DISPLAY_ADAPTER.md):
##
##   PackedInt64Array display_events(generation, after, limit)
##
## Header: [STREAM_VERSION, generation, tick, first_kept, last_serial, count], then [count]
## records of RECORD numbers, oldest first, every serial > [code]after[/code]:
##   serial, tick, kind, source_id, source_team, target_id, amount, origin.x, origin.y,
##   position.x, position.y, source_z, target_z, flags (1 ranged, 2 critical),
##   projectile_kind, section
## Floats are raw IEEE bits. Kinds 0..7 are BattleEvents::Kind (= SimEvent.Type order);
## NOTICE_BASE + BattleNotice::Kind are explicit notices (breach, capture, tower fell...).
## Serials start at 1 per battle and grow by one per event across ticks. Reading is const:
## asking again with the same [code]after[/code] returns the same events.

const STREAM_VERSION: int = 1
const HEADER: int = 6
const RECORD: int = 16
const NOTICE_BASE: int = 64
## BattleNotice::Kind values the display draws or plays; other notices still pass through.
const BREACH: int = 0
const CAPTURE: int = 1
const RETAKE: int = 2
const TOWER_FELL: int = 3
const LAST_NOTICE: int = 63
const MAX_COUNT: int = 1 << 16

var valid: bool = false
var generation: int = 0
## Last tick the owner finished when the packet was written.
var tick: int = 0
## Oldest serial the owner still keeps (events before it are gone for good).
var first_kept: int = 1
var last_serial: int = 0
var events: Array[SiegeDisplayEvent] = []


static func read(packet: PackedInt64Array) -> SiegeEventStream:
	var stream := SiegeEventStream.new()
	stream._parse(packet)
	return stream


func _parse(packet: PackedInt64Array) -> void:
	if packet.size() < HEADER or packet[0] != STREAM_VERSION:
		return
	var count := packet[5]
	if count < 0 or count > MAX_COUNT or packet.size() != HEADER + count * RECORD:
		return
	generation = packet[1]
	tick = packet[2]
	first_kept = packet[3]
	last_serial = packet[4]
	for i in count:
		var item := _record(packet, HEADER + i * RECORD)
		if item == null:
			events.clear()
			return
		events.append(item)
	valid = true


func _record(packet: PackedInt64Array, at: int) -> SiegeDisplayEvent:
	var item := SiegeDisplayEvent.new()
	var kind := packet[at + 2]
	item.generation = generation
	item.serial = packet[at]
	item.tick = packet[at + 1]
	item.section = packet[at + 15]
	if item.serial < 1 or item.tick < 0 or item.tick > tick:
		return null
	if kind >= NOTICE_BASE and kind <= NOTICE_BASE + LAST_NOTICE:
		item.kind = SiegeDisplayEvent.Kind.NOTICE
		item.notice = kind - NOTICE_BASE
		return item
	if kind < 0 or kind > SiegeSnapshotLayout.LAST_KIND:
		return null
	var e := SimEvent.new()
	e.type = kind as SimEvent.Type
	e.source_id = packet[at + 3]
	e.source_team = packet[at + 4]
	e.target_id = packet[at + 5]
	e.amount = packet[at + 6]
	e.from = Vector2(_f(packet[at + 7]), _f(packet[at + 8]))
	e.to = Vector2(_f(packet[at + 9]), _f(packet[at + 10]))
	e.source_z = _f(packet[at + 11])
	e.target_z = _f(packet[at + 12])
	e.ranged = packet[at + 13] & 1 != 0
	e.critical = packet[at + 13] & 2 != 0
	e.projectile_kind = packet[at + 14] as UnitDef.Projectile
	item.kind = SiegeDisplayEvent.Kind.COMBAT
	item.event = e
	return item


## Writes [param items] as a packet (the stand-in owner and tests use it; the C++ owner
## writes the same layout itself).
static func write(
	p_generation: int,
	p_tick: int,
	p_first_kept: int,
	p_last_serial: int,
	items: Array[SiegeDisplayEvent]
) -> PackedInt64Array:
	var out := PackedInt64Array(
		[STREAM_VERSION, p_generation, p_tick, p_first_kept, p_last_serial, items.size()]
	)
	for item in items:
		var row := PackedInt64Array()
		row.resize(RECORD)
		row[0] = item.serial
		row[1] = item.tick
		row[15] = item.section
		if item.kind == SiegeDisplayEvent.Kind.NOTICE:
			row[2] = NOTICE_BASE + item.notice
			row[4] = -1
			row[5] = -1
			row[3] = -1
		else:
			var e := item.event
			row[2] = e.type
			row[3] = e.source_id
			row[4] = e.source_team
			row[5] = e.target_id
			row[6] = e.amount
			row[7] = SiegeSnapshotLayout.bits(e.from.x)
			row[8] = SiegeSnapshotLayout.bits(e.from.y)
			row[9] = SiegeSnapshotLayout.bits(e.to.x)
			row[10] = SiegeSnapshotLayout.bits(e.to.y)
			row[11] = SiegeSnapshotLayout.bits(e.source_z)
			row[12] = SiegeSnapshotLayout.bits(e.target_z)
			row[13] = int(e.ranged) | int(e.critical) << 1
			row[14] = e.projectile_kind
		out.append_array(row)
	return out


static func _f(value: int) -> float:
	return SiegeSnapshotLayout.unbits(value)
