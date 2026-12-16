extends RefCounted
## Presentation protocol v1. The consumer may drop any number of state frames.
## Events are a separate contiguous log. Do not acknowledge until they have
## been accepted into the consumer queue. All arrays are detached values.
const VERSION := 1
const EVENT := 21
const WIDTHS := {
	"roster": 4,
	"actors": 23,
	"squads": 26,
	"intents": 7,
	"stances": 3,
	"postures": 3,
	"pending": 8,
	"modules": 2,
	"path": 2,
	"sections": 5,
	"machines": 17,
	"towers": 10,
	"traps": 4,
	"projectiles": 14,
	"salvos": 22,
	"corpses": 5
}
var _owner: SiegeSession
var _through := 0
var _texts: PackedStringArray


func connect_owner(owner: SiegeSession, world: SimWorld) -> bool:
	if owner == null or _owner != null or world.tick != 0 or owner._tick != 0:
		return false
	if not owner._native.call(&"display_open", owner._generation):
		return false
	if world.talk != null:
		_texts = world.talk.catalog.all_texts()
		if (
			world.commander != null
			and world.siege.incidents != null
			and world.siege.incidents.barn_gold
		):
			_texts.append(SiegeIncidents.BANDIT_LINE)
	_owner = owner
	return true


func _pull(method: StringName) -> Dictionary:
	if _owner == null:
		return {}
	var p: Dictionary = _owner._native.call(method, _owner._generation)
	if (
		p.get("version") != VERSION
		or p.get("generation") != _owner._generation
		or p.get("tick") != _owner._tick
	):
		return {}
	return p


func state() -> Dictionary:
	var p := _pull(&"display_state")
	for key: String in WIDTHS:
		if not p.get(key) is PackedFloat64Array:
			return {}
		var rows: PackedFloat64Array = p[key]
		if rows.size() % (WIDTHS[key] as int):
			return {}
	if p.has("field_ramparts"):
		if not p["field_ramparts"] is PackedFloat64Array:
			return {}
		var field: PackedFloat64Array = p["field_ramparts"]
		if field.size() != 5 or field[0] != 1:
			return {}
		for i in range(1, field.size()):
			if field[i] < 0 or field[i] > 1000000 or field[i] != floorf(field[i]):
				return {}
	return p


func _decode(rows: PackedInt64Array, bits: PackedByteArray, at: int) -> SimEvent:
	if rows[at + 3] < 0 or rows[at + 3] >= SimEvent.Type.size():
		return null
	var e := SimEvent.new()
	e.type = rows[at + 3] as SimEvent.Type
	e.source_id = rows[at + 4]
	e.source_team = rows[at + 5]
	e.target_id = rows[at + 6]
	e.amount = rows[at + 7]
	e.from = Vector2(bits.decode_double((at + 8) * 8), bits.decode_double((at + 9) * 8))
	e.to = Vector2(bits.decode_double((at + 10) * 8), bits.decode_double((at + 11) * 8))
	e.source_z = bits.decode_double((at + 12) * 8)
	e.target_z = bits.decode_double((at + 13) * 8)
	e.ranged = rows[at + 14] != 0
	e.critical = rows[at + 15] != 0
	e.projectile_kind = rows[at + 16] as UnitDef.Projectile
	if e.type == SimEvent.Type.TALK:
		if rows[at + 17] < 0 or rows[at + 17] >= _texts.size() or rows[at + 18] >= _texts.size():
			return null
		e.line = _texts[rows[at + 17]]
		if rows[at + 18] >= 0:
			e.plain = _texts[rows[at + 18]]
		e.priority = rows[at + 19]
		e.wink = rows[at + 20] != 0
	return e


## Does not sample state or acknowledge messages automatically.
func pending() -> Dictionary:
	var p := _pull(&"display_events")
	if p.get("after") != _through or not p.get("rows") is PackedInt64Array:
		return {}
	var rows: PackedInt64Array = p.rows
	if rows.size() != ((p.through as int) - _through) * EVENT:
		return {}
	var bits := rows.to_byte_array()
	var events: Array[SimEvent] = []
	var order: Array = []
	var next := _through
	for at in range(0, rows.size(), EVENT):
		next += 1
		var tick := rows[at + 1]
		if rows[at] != next or tick < 1 or tick > _owner._tick:
			return {}
		if rows[at + 2] == 1:
			order.append([next, tick, &"notice", rows[at + 3], rows[at + 4]])
		elif rows[at + 2] == 0:
			var e := _decode(rows, bits, at)
			if e == null:
				return {}
			order.append([next, tick, &"combat", events.size()])
			events.append(e)
		else:
			return {}
	p.erase("rows")
	p.order = order
	p.events = events
	return p


## Cursor already confirmed by this generation's single reader.
func acknowledged() -> int:
	return _through


func acknowledge(generation: int, through: int) -> bool:
	if _owner == null or generation != _owner._generation:
		return false
	if not _owner._native.call(&"display_ack", generation, through):
		return false
	_through = through
	return true
