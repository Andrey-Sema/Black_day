class_name TargetMirror
extends RefCounted
## Native candidate search is a cache, never the source of truth for the battle.

const CLASS: StringName = &"NativeTargets"
const FALLBACK: int = -2
const PRESENT: int = 1
const ALIVE: int = 2
const SABOTEUR: int = 4

## Opt in until end-to-end timings (including dirty packing) justify the default.
static var enabled: bool = false
static var verify: bool = false
static var simd: bool = false
static var dense_window: bool = false

var calls: int = 0
var fallbacks: int = 0
var dense_window_active: bool = false

var _kernel: Object
var _pending: Dictionary[int, SimUnit] = {}
var _ids := PackedInt64Array()
var _positions := PackedVector2Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()
var _teams := PackedInt64Array()
var _flags := PackedByteArray()


static func create(cell_size: float, bounds: Rect2 = Rect2()) -> TargetMirror:
	if not enabled or not NativeBridge.enabled or not ClassDB.class_exists(CLASS):
		return null
	var kernel: Object = ClassDB.instantiate(CLASS)
	if kernel == null:
		return null
	for method: StringName in [
		&"version", &"configure", &"move_body", &"set_simd", &"sync", &"nearest"
	]:
		if not kernel.has_method(method):
			return null
	var version: int = kernel.call(&"version")
	if version != 1:
		return null
	var configured: bool = kernel.call(&"configure", cell_size)
	if not configured:
		return null
	var mirror := TargetMirror.new()
	if dense_window and bounds.has_area() and kernel.has_method(&"configure_window"):
		var first := Vector2i(
			floori(bounds.position.x / cell_size), floori(bounds.position.y / cell_size)
		)
		var last := Vector2i(floori(bounds.end.x / cell_size), floori(bounds.end.y / cell_size))
		mirror.dense_window_active = kernel.call(
			&"configure_window", first.x, first.y, last.x - first.x + 1, last.y - first.y + 1
		)
	kernel.call(&"set_simd", simd)
	mirror._kernel = kernel
	return mirror


## A removed unit is still in the pending set, but its in_grid flag clears its native row.
func mark(unit: SimUnit) -> void:
	if _kernel != null:
		_pending[unit.id] = unit


## Positions are the hot column: write them without repacking static body data.
## Newly inserted rows and rare invalid positions still go through the full validated sync.
func move(unit: SimUnit) -> void:
	if _kernel == null or _pending.has(unit.id):
		return
	var updated: bool = _kernel.call(&"move_body", unit.id, unit.pos)
	if not updated:
		mark(unit)


func find(world: SimWorld, unit: SimUnit, reach: float) -> int:
	if _kernel == null or not _sync():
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
	var row := 0
	for id in _pending:
		var unit := _pending[id]
		_ids[row] = id
		_positions[row] = unit.pos
		_radii[row] = unit.def.radius
		_heights[row] = unit.z
		_teams[row] = unit.team
		var flags := PRESENT if unit.in_grid else 0
		if unit.is_alive():
			flags |= ALIVE
		if unit.def.has_tag(&"saboteur"):
			flags |= SABOTEUR
		_flags[row] = flags
		row += 1
	var synced: bool = _kernel.call(&"sync", _ids, _positions, _radii, _heights, _teams, _flags)
	_pending.clear()
	if not synced:
		_kernel = null
	return synced
