class_name SiegeTestSource
extends RefCounted
## A stand-in siege owner with the API of SiegeSession (step / snapshot / frame) and the
## snapshot layout of NativeSiegeSession protocol 10, so the display adapter can be built and
## tested without the native library. Not a simulation: events and wall damage follow a fixed
## script, and every event is numbered so a test can tell a duplicate or a gap.
##
## Tick t (from 1) emits t % 3 combat events; event i of tick t has amount t * 100 + i.
## Kinds go FIRE, HIT, DIED. Two soldiers walk towards each other.

const KINDS: Array[SimEvent.Type] = [SimEvent.Type.FIRE, SimEvent.Type.HIT, SimEvent.Type.DIED]
const SECTION_HP: int = 400

var generation: int
## tick -> section index that drops to zero health on that tick.
var breaches: Dictionary[int, int] = {}
## tick -> section index restored to full health on that tick (night repair).
var repairs: Dictionary[int, int] = {}
## Tick on which the defenders win and the owner refuses further steps (0: never).
var finish_at: int = 0
## Protocol written into snapshots (tests set another to check the adapter refuses it).
var version: int = 10

var _tick: int = 0
var _winner: int = -1
var _aborted: bool = false
var _rejected: int = 0
var _events_total: int = 0
var _sections := PackedInt64Array()
var _events: Array[SimEvent] = []


func _init(p_generation: int, sections: int = 6) -> void:
	generation = p_generation
	_sections.resize(sections)
	_sections.fill(SECTION_HP)


func step(_commands := PackedInt64Array()) -> bool:
	if _aborted or _winner != -1:
		_rejected += 1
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
		e.projectile_kind = UnitDef.Projectile.ARROW if e.ranged else UnitDef.Projectile.NONE
		_events.append(e)
	_events_total += _events.size()
	if breaches.has(_tick):
		_sections[breaches[_tick]] = 0
	if repairs.has(_tick):
		_sections[repairs[_tick]] = SECTION_HP
	if finish_at > 0 and _tick >= finish_at:
		_winner = 0
	return true


## Owner failure: later frames carry no snapshot, later steps are refused.
func abort() -> void:
	_aborted = true


func snapshot() -> PackedInt64Array:
	if _aborted:
		return PackedInt64Array()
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


## Same keys as NativeSiegeSession.frame().
func frame() -> Dictionary:
	var result := {
		"version": version,
		"generation": generation,
		"tick": _tick,
		"aborted": _aborted,
		"rejected": _rejected
	}
	if _aborted:
		return result
	var data := snapshot()
	result.merge(
		{
			"winner": _winner,
			"commands": 0,
			"events": _events_total,
			"defenders_lost": 0,
			"attackers_lost": 0,
			"snapshot": data,
			"snapshot_hash": hash(data)
		}
	)
	return result


static func _f(value: float) -> int:
	return SiegeSnapshotLayout.bits(value)
