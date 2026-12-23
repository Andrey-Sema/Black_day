class_name SiegeSegment
extends RefCounted
## A section of the wall. Passage is derived from damage and the two gate barriers.

enum State { INTACT, DAMAGED, CRITICAL, BREACHED }
enum GateState { SHUT, OPEN, BROKEN }

var index: int
var band: Vector2
var max_hp: int
var level: int = 1
## Dismantled masonry is an intentional opening, not a breach that can be repaired.
var dismantled: bool = false
## Emplacement replacing an empty section of masonry; empty after the tower falls.
var tower_profile: StringName = &""
## One of the castle's own towers stands at the parapet here: no ladder reaches the walk.
var closed: bool = false
## The tower takes the whole walk: nobody can be posted here either.
var bare: bool = false
var hp: int:
	set(value):
		var changed := (hp == 0) != (value == 0)
		hp = value
		if changed:
			_update_passage()
var gate: bool:
	set(value):
		if gate == value:
			return
		gate = value
		if hp != 0 and leaves_open and grate_raised:
			_update_passage()
var leaves_open: bool = false:
	set(value):
		if leaves_open == value:
			return
		leaves_open = value
		if hp != 0 and gate and grate_raised:
			_update_passage()
var grate_raised: bool = true:
	set(value):
		if grate_raised == value:
			return
		grate_raised = value
		if hp != 0 and gate and leaves_open:
			_update_passage()
var captured: bool = false
var heat_until: int = 0
## Owned by a single simulation, observed only by the optional siege kernel.
var siege_stamp: PassageStamp
var _passages: WallPassageIndex


class PassageStamp:
	var revision: int = 0


func _init(p_index: int, p_band: Vector2, capacity: int, is_gate: bool) -> void:
	index = p_index
	band = p_band
	max_hp = capacity
	hp = capacity
	gate = is_gate


## Only front sections are tracked by a fortress's index. The ring's rear and sides
## still use their own navigation geometry.
func track_passage(passages: WallPassageIndex) -> void:
	_passages = passages
	_update_passage()


func _update_passage() -> void:
	if siege_stamp != null:
		siege_stamp.revision += 1
	if _passages != null:
		_passages.change(index, passable())


func state() -> State:
	if hp == 0:
		return State.BREACHED
	if hp * 3 <= max_hp:
		return State.CRITICAL
	if hp * 3 <= max_hp * 2:
		return State.DAMAGED
	return State.INTACT


## A module that changes between wall and gate starts whole.
func make_gate(on: bool, catalog: SiegeCatalog) -> void:
	if gate == on:
		return
	reset_gate()
	max_hp = roundi(catalog.number("gate_hp" if on else "wall_hp"))
	hp = max_hp
	gate = on


func gate_state() -> GateState:
	if hp == 0:
		return GateState.BROKEN
	return GateState.OPEN if leaves_open and grate_raised else GateState.SHUT


func passable() -> bool:
	return hp == 0 or (gate and leaves_open and grate_raised)


func center() -> float:
	return (band.x + band.y) * 0.5


func contains(y: float, margin: float = 0.0) -> bool:
	return y >= band.x + margin and y <= band.y - margin


func reinforce(amount: int) -> void:
	level = 2
	max_hp += amount
	hp += amount


func damage(amount: int) -> void:
	hp = maxi(0, hp - maxi(0, amount))


func repair(amount: int) -> void:
	if dismantled:
		return
	hp = mini(max_hp, hp + maxi(0, amount))


## Rebuilt gates start closed and operable, with the portcullis raised.
func reset_gate() -> void:
	leaves_open = false
	grate_raised = true
