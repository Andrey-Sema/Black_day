class_name SiegeSnapshotLayout
extends RefCounted
## Reads the PackedInt64Array that NativeSiegeSession.snapshot() publishes (owner protocol 10,
## see docs/performance/siege_cpp/NATIVE_SESSION.md and DISPLAY_ADAPTER.md). Only the parts the
## display needs are decoded: the header, wall sections, live soldiers (a few columns) and the
## combat events of the tick the snapshot was taken after. Floats are raw IEEE bits.
## Any other protocol is refused: a new layout must be read on purpose, never guessed.

const SUPPORTED: Array[int] = [10]
const HEADER: int = 15
const ACTOR: int = 35
const PROJECTILE: int = 14
const CORPSE: int = 4
const EVENT: int = 14
## Highest event kind the owner writes (BattleEvents::Kind, same order as SimEvent.Type).
const LAST_KIND: int = SimEvent.Type.IMPACT
const MAX_COUNT: int = 1 << 20

var valid: bool = false
var version: int = 0
var generation: int = 0
var tick: int = -1
var winner: int = -1
## 0 assault, 1 night, 2 over.
var phase: int = 0
var keep_hp: int = 0
var section_hp := PackedInt64Array()
var actor_count: int = 0
var event_count: int = 0

var _data := PackedInt64Array()
var _actors_at: int = 0
var _events_at: int = 0


## Reads [param data]. The result is never null: check [member valid].
static func read(data: PackedInt64Array) -> SiegeSnapshotLayout:
	var layout := SiegeSnapshotLayout.new()
	layout._parse(data)
	return layout


static func bits(value: float) -> int:
	var buf := PackedByteArray()
	buf.resize(8)
	buf.encode_double(0, value)
	return buf.decode_s64(0)


static func unbits(value: int) -> float:
	var buf := PackedByteArray()
	buf.resize(8)
	buf.encode_s64(0, value)
	return buf.decode_double(0)


func _parse(data: PackedInt64Array) -> void:
	if data.size() < HEADER or data[0] not in SUPPORTED:
		return
	var sections := data[HEADER - 1]
	var at := HEADER + sections * 2
	if sections < 0 or sections > MAX_COUNT or at >= data.size():
		return
	var soldiers := _block(data, at, ACTOR)
	var projectiles := _block(data, at + 1 + soldiers * ACTOR, PROJECTILE)
	var corpses_at := at + 1 + soldiers * ACTOR + 1 + projectiles * PROJECTILE
	var corpses := _block(data, corpses_at, CORPSE)
	var events_at := corpses_at + 1 + corpses * CORPSE
	var happened := _block(data, events_at, EVENT)
	if soldiers < 0 or projectiles < 0 or corpses < 0 or happened < 0:
		return
	_data = data
	version = data[0]
	generation = data[1]
	tick = data[2]
	winner = data[4]
	phase = data[5]
	keep_hp = data[9]
	section_hp.resize(sections)
	for i in sections:
		section_hp[i] = data[HEADER + i * 2]
	actor_count = soldiers
	_actors_at = at + 1
	event_count = happened
	_events_at = events_at + 1
	valid = true


## Count at [param at] of a block of [param stride]-wide rows, or -1 if it does not fit.
static func _block(data: PackedInt64Array, at: int, stride: int) -> int:
	if at < 0 or at >= data.size():
		return -1
	var count := data[at]
	if count < 0 or count > MAX_COUNT or at + 1 + count * stride > data.size():
		return -1
	return count


## The combat events of this snapshot's tick, in the owner's order; empty if a kind is unknown
## (check [method events_known] to tell that from a quiet tick).
func events() -> Array[SimEvent]:
	var out: Array[SimEvent] = []
	for i in event_count:
		var row := _events_at + i * EVENT
		var kind := _data[row]
		if kind < 0 or kind > LAST_KIND:
			return []
		var e := SimEvent.new()
		e.type = kind as SimEvent.Type
		e.source_id = _data[row + 1]
		e.source_team = _data[row + 2]
		e.target_id = _data[row + 3]
		e.amount = _data[row + 4]
		e.from = Vector2(unbits(_data[row + 5]), unbits(_data[row + 6]))
		e.to = Vector2(unbits(_data[row + 7]), unbits(_data[row + 8]))
		e.source_z = unbits(_data[row + 9])
		e.target_z = unbits(_data[row + 10])
		e.ranged = _data[row + 11] != 0
		e.critical = _data[row + 12] != 0
		e.projectile_kind = _data[row + 13] as UnitDef.Projectile
		out.append(e)
	return out


## Whether every event kind is one the display knows (events() is empty otherwise).
func events_known() -> bool:
	for i in event_count:
		var kind := _data[_events_at + i * EVENT]
		if kind < 0 or kind > LAST_KIND:
			return false
	return true


## Live soldiers for drawing: id, team, hp, max hp, squad, position, height.
func actors() -> Dictionary:
	var ids := PackedInt64Array()
	var teams := PackedInt32Array()
	var hp := PackedInt32Array()
	var max_hp := PackedInt32Array()
	var squads := PackedInt64Array()
	var positions := PackedVector2Array()
	var heights := PackedFloat32Array()
	# Packed arrays are values: each is resized by name, not through a loop over copies.
	ids.resize(actor_count)
	teams.resize(actor_count)
	hp.resize(actor_count)
	max_hp.resize(actor_count)
	squads.resize(actor_count)
	positions.resize(actor_count)
	heights.resize(actor_count)
	for i in actor_count:
		var row := _actors_at + i * ACTOR
		ids[i] = _data[row]
		teams[i] = _data[row + 1]
		hp[i] = _data[row + 2]
		max_hp[i] = _data[row + 3]
		squads[i] = _data[row + 4]
		positions[i] = Vector2(unbits(_data[row + 5]), unbits(_data[row + 6]))
		heights[i] = unbits(_data[row + 7])
	return {
		"ids": ids,
		"teams": teams,
		"hp": hp,
		"max_hp": max_hp,
		"squads": squads,
		"positions": positions,
		"heights": heights
	}
