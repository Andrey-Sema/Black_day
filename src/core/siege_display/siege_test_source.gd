class_name SiegeTestSource
extends RefCounted
## A stand-in for the native siege owner and its presentation protocol v1 in one object:
## step(commands) like SiegeSession, and state() / pending() / acknowledge() like
## SiegePublication, with the same keys, row widths and log rules (messages stay until
## acknowledged; past [member capacity] unacknowledged messages the owner refuses to step).
## Not a simulation: messages follow a fixed script and are numbered so a test can tell a
## duplicate or a gap.
##
## Tick t (from 1) emits t % 3 combat events (FIRE, HIT, DIED; event i has amount
## t * 100 + i), a line of speech on every seventh tick, then the notices scheduled for t.

const VERSION: int = 1
const KINDS: Array[SimEvent.Type] = [SimEvent.Type.FIRE, SimEvent.Type.HIT, SimEvent.Type.DIED]
const ACTOR: int = 23
const SECTION: int = 5
const SECTION_HP: int = 400
const TABLES: Array[String] = [
	"roster",
	"squads",
	"intents",
	"stances",
	"modules",
	"path",
	"machines",
	"towers",
	"traps",
	"projectiles",
	"salvos",
	"corpses"
]

var generation: int
## tick -> [notice kind, object, notice kind, object...] reported on that tick.
var notices: Dictionary[int, PackedInt64Array] = {}
## Tick on which the defenders win and the owner refuses further steps (0: never).
var finish_at: int = 0
## Unacknowledged messages past which the owner refuses to step (the native owner: 65 536).
var capacity: int = 65536

var _tick: int = 0
var _winner: int = -1
var _sections := PackedInt64Array()
var _acknowledged: int = 0
## Unacknowledged log: [serial, tick, &"combat", event] or [serial, tick, &"notice", kind, id].
var _log: Array[Array] = []


func _init(p_generation: int, sections: int = 6) -> void:
	generation = p_generation
	_sections.resize(sections)
	_sections.fill(SECTION_HP)


func step(_commands := PackedInt64Array()) -> bool:
	if _winner != -1 or _log.size() >= capacity:
		return false
	_tick += 1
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
		_log.append([_serial() + 1, _tick, &"combat", e])
	if _tick % 7 == 0:
		var line := SimEvent.new()
		line.type = SimEvent.Type.TALK
		line.source_id = 1
		line.source_team = 0
		line.from = Vector2(100 + _tick, 200)
		line.line = "Hold the line! (%d)" % _tick
		line.plain = "Hold the line."
		line.priority = 1 + _tick % 3
		line.wink = _tick % 2 == 0
		_log.append([_serial() + 1, _tick, &"combat", line])
	var told: PackedInt64Array = notices.get(_tick, PackedInt64Array())
	for i in range(0, told.size(), 2):
		_log.append([_serial() + 1, _tick, &"notice", told[i], told[i + 1]])
		if told[i] == SiegeDisplayEvent.BREACH:
			_sections[told[i + 1]] = 0
	if finish_at > 0 and _tick >= finish_at:
		_winner = 0
	return true


func _serial() -> int:
	return _acknowledged + _log.size()


func state() -> Dictionary:
	var actors := PackedFloat64Array()
	for id: int in [1, 2]:
		var row := PackedFloat64Array()
		row.resize(ACTOR)
		row[0] = id
		row[1] = id
		row[3] = id - 1
		row[4] = 50
		row[5] = 60
		row[6] = 100.0 + _tick if id == 1 else 400.0 - _tick
		row[7] = 200.0
		actors.append_array(row)
	var sections := PackedFloat64Array()
	for i in _sections.size():
		sections.append_array(PackedFloat64Array([i, _sections[i], 0, 0, 0]))
	var out := {
		"version": VERSION,
		"generation": generation,
		"tick": _tick,
		"through": _serial(),
		"winner": _winner,
		"keep_hp": 100,
		"actors": actors,
		"sections": sections
	}
	for key in TABLES:
		out[key] = PackedFloat64Array()
	return out


## Every unacknowledged message (the native owner repeats them until acknowledged).
func pending() -> Dictionary:
	var order: Array = []
	var events: Array[SimEvent] = []
	for entry in _log:
		if entry[2] == &"combat":
			order.append([entry[0], entry[1], &"combat", events.size()])
			events.append(entry[3])
		else:
			order.append(entry.duplicate())
	return {
		"version": VERSION,
		"generation": generation,
		"tick": _tick,
		"after": _acknowledged,
		"through": _serial(),
		"order": order,
		"events": events
	}


func acknowledge(p_generation: int, through: int) -> bool:
	if p_generation != generation or through < _acknowledged or through > _serial():
		return false
	_log = _log.slice(through - _acknowledged)
	_acknowledged = through
	return true


## Unacknowledged messages the owner holds.
func held() -> int:
	return _log.size()
