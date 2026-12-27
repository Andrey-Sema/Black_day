class_name PackedBattleRead
extends RefCounted
## Read-only view of an already accepted native display frame. Never polls the owner.
## Full detached actor rows allow a consumer to recover after skipped display frames.
## Mutable gameplay and reserve objects remain in the existing compatibility world.

const ACTOR_WIDTH: int = 23
const SQUAD_WIDTH: int = 26

var _source: SiegeDisplayFrame
var _world_id: int
var _generation: int
var _tick: int
var _display_serial: int
var _packet_serial: int
var _packet_base: int
var _through: int
var _actors := PackedFloat64Array()
var _squads := PackedFloat64Array()
var _roster_size: int
var _gone := PackedInt32Array()
var _facts := PackedInt32Array()


static func capture(world: SimWorld, frame: SiegeDisplayFrame) -> PackedBattleRead:
	if not _accepted(world, frame):
		return null
	var p := frame.presentation
	var actor_rows: PackedFloat64Array = p.actors
	var squad_rows: PackedFloat64Array = p.squads
	if (
		actor_rows.size() != ACTOR_WIDTH * world.units.size()
		or squad_rows.size() != SQUAD_WIDTH * world.squads.size()
	):
		return null
	var read := PackedBattleRead.new()
	read._source = frame
	read._world_id = world.get_instance_id()
	read._generation = frame.generation
	read._tick = frame.tick
	read._display_serial = frame.serial
	read._packet_serial = p.serial
	read._packet_base = p.base
	read._through = frame.through
	read._actors = actor_rows.duplicate()
	read._squads = squad_rows.duplicate()
	read._roster_size = (p.roster as PackedFloat64Array).size()
	read._gone = (p.actor_gone as PackedInt32Array).duplicate()
	read._facts = (p.actor_facts as PackedInt32Array).duplicate()
	return read


static func _accepted(world: SimWorld, frame: SiegeDisplayFrame) -> bool:
	if (
		world == null
		or frame == null
		or world.cpp_owner == null
		or world.cpp_failed
		or frame.generation <= 0
		or frame.generation != world.cpp_generation
		or frame.tick != world.tick
		or frame.tick != world.cpp_ticks
		or frame.serial <= 0
	):
		return false
	var p := frame.presentation
	return (
		p.is_read_only()
		and p.get("version") == 1
		and p.get("generation") == frame.generation
		and p.get("tick") == frame.tick
		and p.get("through") == frame.through
		and p.get("winner") == frame.winner
		and p.get("serial") is int
		and (p.serial as int) > 0
		and p.get("base") is int
		and (p.base as int) >= 0
		and (p.serial as int) == (p.base as int) + 1
		and p.get("actors") is PackedFloat64Array
		and p.get("squads") is PackedFloat64Array
		and p.get("roster") is PackedFloat64Array
		and (p.roster as PackedFloat64Array).size() % 4 == 0
		and p.get("actor_gone") is PackedInt32Array
		and p.get("actor_facts") is PackedInt32Array
	)


## GDS packed arrays are passed by reference. Expose independent copies to
## external readers, keeping the retained generation/tick snapshot unchanged.
func actors() -> PackedFloat64Array:
	return _actors.duplicate()


func squads() -> PackedFloat64Array:
	return _squads.duplicate()


## Module-internal query borrow, read-only by convention. PackedHover uses
## scalar indexing only; no writes, resize, sorting or retained mutable alias.
func _borrow_actors_for_query() -> PackedFloat64Array:
	return _actors


func tick() -> int:
	return _tick


func generation() -> int:
	return _generation


func serial() -> int:
	return _display_serial


func through() -> int:
	return _through


func current(world: SimWorld, frame: SiegeDisplayFrame) -> bool:
	return (
		_accepted(world, frame)
		and frame == _source
		and world.get_instance_id() == _world_id
		and frame.generation == _generation
		and frame.tick == _tick
		and frame.serial == _display_serial
		and frame.through == _through
		and frame.presentation.serial == _packet_serial
	)


## A skipped display or native delta serial never inherits row offsets.
func adjacent_after(previous: PackedBattleRead) -> bool:
	return (
		previous != null
		and _world_id == previous._world_id
		and _generation == previous._generation
		and _tick > previous._tick
		and _display_serial == previous._display_serial + 1
		and _packet_base == previous._packet_serial
	)


## Reuse row offsets only across adjacent reports with no births or deaths.
func stable_roster_after(previous: PackedBattleRead) -> bool:
	return (
		adjacent_after(previous)
		and _roster_size == previous._roster_size
		and _actors.size() == previous._actors.size()
		and _squads.size() == previous._squads.size()
		and _gone.is_empty()
	)


func roster_changed_after(previous: PackedBattleRead) -> bool:
	return previous == null or _roster_size != previous._roster_size


func changed_facts() -> PackedInt32Array:
	return _facts.duplicate()


func _borrow_facts_for_query() -> PackedInt32Array:
	return _facts
