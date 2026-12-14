class_name TargetMirror
extends RefCounted
## Native candidate search is a cache, never the source of truth for the battle. The mirror
## (NativeTargets, native/src) keeps every body on the grid in flat arrays; SoldierBatch steps
## whole squads on it (0.27.0).

const CLASS: StringName = &"NativeTargets"
## What NativeTargets.version must say (native/src/native_targets.h).
const VERSION: int = 3
const FALLBACK: int = -2
## Per-body flags (NativeTargets::kFlag*).
const PRESENT: int = 1
const ALIVE: int = 2
const SABOTEUR: int = 4
const CAVALRY: int = 8
const RANGED: int = 16
const BRACE: int = 32
const FLYER: int = 64
## Moves queued past this are written at once (a world that never searches still stays small).
const MAX_QUEUED_MOVES: int = 65536

## Per-soldier native search (find) for UnitAI: opt in until end-to-end timings justify the
## default. The mirror itself also exists for the squad kernel (SoldierBatch, 0.27.0).
static var enabled: bool = false
static var verify: bool = false
static var simd: bool = false

## Whether UnitAI asks this mirror per soldier (TargetMirror.enabled when the world was made).
var searches: bool = false
var calls: int = 0
var fallbacks: int = 0

var _kernel: Object
var _pending: Dictionary[int, SimUnit] = {}
## Bodies moved since the last query: their positions go over in one call (move_bodies).
var _moved: Array[SimUnit] = []
var _ids := PackedInt64Array()
var _positions := PackedVector2Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()
var _teams := PackedInt64Array()
var _flags := PackedByteArray()
var _speeds := PackedFloat64Array()
var _reaches := PackedFloat64Array()


## [param for_soldiers]: the squad kernel wants the mirror even without per-soldier search.
static func create(cell_size: float, for_soldiers: bool = false) -> TargetMirror:
	if not (enabled or for_soldiers) or not NativeBridge.enabled or not ClassDB.class_exists(CLASS):
		return null
	var kind := CLASS
	if SiegeSquads.enabled and SiegeSoldiers.enabled and ClassDB.class_exists(&"NativeBattle"):
		kind = &"NativeBattle"
	var kernel: Object = ClassDB.instantiate(kind)
	if kernel == null:
		return null
	for method: StringName in [
		&"version",
		&"configure",
		&"move_bodies",
		&"set_simd",
		&"sync",
		&"nearest",
		&"configure_soldiers",
		&"soldiers",
		&"body"
	]:
		if not kernel.has_method(method):
			return null
	var version: int = kernel.call(&"version")
	if version != VERSION:
		return null
	var configured: bool = kernel.call(&"configure", cell_size)
	if not configured:
		return null
	var mirror := TargetMirror.new()
	mirror.searches = enabled
	kernel.call(&"set_simd", simd)
	mirror._kernel = kernel
	return mirror


## A removed unit is still in the pending set, but its in_grid flag clears its native row.
func mark(unit: SimUnit) -> void:
	if _kernel != null:
		_pending[unit.id] = unit


## Positions are the hot column: queue the body and write all queued positions in one call
## before the next query (flush). Static body data goes through the validated sync.
func move(unit: SimUnit) -> void:
	if _kernel == null:
		return
	_moved.append(unit)
	if _moved.size() >= MAX_QUEUED_MOVES:
		flush()


## The C++ squad kernel (NativeTargets.soldiers); false when the library refuses them.
func configure_soldiers(constants: PackedFloat64Array) -> bool:
	return _kernel != null and _kernel.call(&"configure_soldiers", constants)


## One squad's soldiers from member [param start] on (see SoldierBatch). Flush first.
func soldiers(input: PackedFloat64Array, start: int) -> PackedFloat64Array:
	return _kernel.call(&"soldiers", input, start)


## What the mirror holds for [param id] (NativeTargets.body; tests compare it with the unit).
func body(id: int) -> PackedFloat64Array:
	return _kernel.call(&"body", id)


func find(world: SimWorld, unit: SimUnit, reach: float) -> int:
	if _kernel == null or not flush():
		fallbacks += 1
		return FALLBACK
	var result: int = _kernel.call(
		&"nearest",
		unit.pos,
		unit.def.radius,
		reach,
		world.max_body_radius,
		unit.team,
		world.morale != null
	)
	if result >= 0:
		var candidate := world.get_unit(result)
		if candidate == null or not candidate.is_alive():
			result = FALLBACK
		elif world.siege != null and not world.siege.melee_possible(unit, candidate):
			# A rejected best candidate says nothing about the next one. Use the exact
			# reference, which handles wall visibility, breaches and different heights.
			result = FALLBACK
	if result == FALLBACK:
		fallbacks += 1
	else:
		calls += 1
	return result


## Brings the mirror up to date: changed bodies, then moved positions. False (and the mirror
## retires for good) when a body cannot be mirrored, e.g. an invalid position.
func flush() -> bool:
	if _kernel == null:
		return false
	if not _pending.is_empty() and not _sync():
		return false
	var moved := _moved.size()
	if moved == 0:
		return true
	_ids.resize(moved)
	_positions.resize(moved)
	for row in moved:
		var unit := _moved[row]
		_ids[row] = unit.id
		_positions[row] = unit.pos
	var failed: int = _kernel.call(&"move_bodies", _ids, _positions)
	if failed > 0:
		for unit in _moved:
			mark(unit)  # the validated sync below retires the mirror
	_moved.clear()
	return failed == 0 or _sync()


func _sync() -> bool:
	var count := _pending.size()
	if count == 0:
		return true
	_ids.resize(count)
	_positions.resize(count)
	_radii.resize(count)
	_heights.resize(count)
	_teams.resize(count)
	_flags.resize(count)
	_speeds.resize(count)
	_reaches.resize(count)
	var row := 0
	for id in _pending:
		var unit := _pending[id]
		_ids[row] = id
		_positions[row] = unit.pos
		_radii[row] = unit.def.radius
		_heights[row] = unit.z
		_teams[row] = unit.team
		_speeds[row] = unit.def.speed
		_reaches[row] = unit.def.attack_range
		var flags := PRESENT if unit.in_grid else 0
		if unit.is_alive():
			flags |= ALIVE
		if unit.def.has_tag(&"saboteur"):
			flags |= SABOTEUR
		if unit.def.has_tag(&"cavalry"):
			flags |= CAVALRY
		if unit.def.is_ranged():
			flags |= RANGED
		if unit.def.can_brace():
			flags |= BRACE
		if unit.def.flyer:
			flags |= FLYER
		_flags[row] = flags
		row += 1
	var synced: bool = _kernel.call(
		&"sync", _ids, _positions, _radii, _heights, _teams, _flags, _speeds, _reaches
	)
	_pending.clear()
	if not synced:
		_kernel = null
	return synced


## A v3 field library without the optional siege interface remains fully usable on the field.
func siege_kernel() -> Object:
	if _kernel == null or not _kernel.has_method(&"siege_version"):
		return null
	if not _kernel.has_method(&"install_siege") or not _kernel.has_method(&"siege_soldiers"):
		return null
	return _kernel if _kernel.call(&"siege_version") == 1 else null
