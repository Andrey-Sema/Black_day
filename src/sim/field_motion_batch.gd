class_name FieldMotionBatch
extends RefCounted
## Opt-in native-owned settlement after melee and projectiles, for open fields only.
## The native generation owns the three rolling push columns between calls. Its result
## is published into the existing world in stable order, with one coherent transfer.
## Walls or an active native target mirror must still use the original phase.

const VERSION: int = 1
const VECTOR_STRIDE: int = 3
const COUNTER_STRIDE: int = 2
const ENGAGED: int = 16

static var enabled: bool = false

var calls: int = 0
var observer: Callable  ## Optional tool observer; the simulation never reads a clock.

var _kernel: Object
var _last_tick: int = 0
var _positions := PackedVector2Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()
var _ids := PackedInt64Array()
var _flags := PackedByteArray()
var _previous := PackedVector2Array()
var _speeds := PackedFloat64Array()
var _counters := PackedInt64Array()
var _rules := PackedFloat64Array(
	[
		Movement.OVERLAP_TOLERANCE,
		Movement.MAX_PUSHES_PER_UNIT,
		Movement.PUSH_TICKS,
		SimWorld.TICK_RATE,
		Movement.STILL_THRESHOLD,
		Movement.RUN_THRESHOLD,
		Movement.RUN_DECAY_PER_STILL_TICK,
		SimWorld.TICK_RATE * 10,
	]
)


static func create(kernel: Object) -> FieldMotionBatch:
	if (
		not enabled
		or not kernel.has_method(&"field_motion_version")
		or not kernel.has_method(&"field_motion")
		or not kernel.has_method(&"field_motion_history")
	):
		return null
	var version: int = kernel.call(&"field_motion_version")
	if version != VERSION:
		return null
	var path := FieldMotionBatch.new()
	path._kernel = kernel
	return path


## Returns true only after the entire native phase was validated and published.
func try_step(world: SimWorld) -> bool:
	if _kernel == null:
		return false
	if world.siege != null or world.grid.target_mirror != null or world.tick != _last_tick + 1:
		stop(world)
		return false
	if _last_tick == 0:
		for unit in world.units:
			if (
				unit.push_carry != Vector2.ZERO
				or unit.push_later != Vector2.ZERO
				or unit.push_last != Vector2.ZERO
			):
				stop(world)
				return false
	var units := world.units
	_pack(world.tick, units)
	var tracing := observer.is_valid()
	if tracing:
		observer.call(&"field_pack")
	var output: Array = _kernel.call(
		&"field_motion",
		_positions,
		_radii,
		_heights,
		_ids,
		_flags,
		_previous,
		_speeds,
		_counters,
		world.bounds,
		_rules,
		world.max_body_radius,
		world.tick
	)
	if tracing:
		observer.call(&"field_kernel")
	if not _publish(world, units, output):
		world.report("Field motion rejected at tick %d; using reference" % world.tick)
		stop(world)
		return false
	_last_tick = world.tick
	calls += 1
	if tracing:
		observer.call(&"field_publish")
	return true


func _pack(tick: int, units: Array[SimUnit]) -> void:
	var count := units.size()
	_positions.resize(count)
	_radii.resize(count)
	_heights.resize(count)
	_ids.resize(count)
	_flags.resize(count)
	_previous.resize(count)
	_speeds.resize(count)
	_counters.resize(COUNTER_STRIDE * count)
	for i in count:
		var unit := units[i]
		var stats := unit.def
		var still := unit.still_ticks
		var id := unit.id
		var counter := COUNTER_STRIDE * i
		_positions[i] = unit.pos
		_radii[i] = stats.radius
		_heights[i] = unit.z
		_ids[i] = id
		_previous[i] = unit.prev_pos
		_speeds[i] = stats.speed
		_counters[counter] = unit.run_ticks
		_counters[counter + 1] = still
		var flags := ENGAGED if unit.engaged_ticks > 0 else 0
		if unit.is_alive():
			flags |= NativeBridge.ALIVE
			if still >= Movement.SETTLED_TICKS:
				flags |= NativeBridge.SETTLED
			elif (id + tick) % 2 == 0:
				flags |= NativeBridge.LOOKS
			if stats.civilian:
				flags |= NativeBridge.SLIPS
		_flags[i] = flags


static func _publish(world: SimWorld, units: Array[SimUnit], output: Array) -> bool:
	if (
		output.size() != 3
		or not output[0] is int
		or not output[1] is PackedVector2Array
		or not output[2] is PackedInt64Array
	):
		return false
	var epoch: int = output[0]
	if epoch != world.tick:
		return false
	var vectors: PackedVector2Array = output[1]
	var counters: PackedInt64Array = output[2]
	var count := units.size()
	if vectors.size() != VECTOR_STRIDE * count or counters.size() != COUNTER_STRIDE * count:
		return false
	for i in count:
		var unit := units[i]
		var vector := VECTOR_STRIDE * i
		var counter := COUNTER_STRIDE * i
		var shove := vectors[vector + 2]
		unit.shoved = shove
		if shove != Vector2.ZERO:
			unit.pos = vectors[vector]
			world.grid.move(unit)
		unit.velocity = vectors[vector + 1]
		unit.run_ticks = counters[counter]
		unit.still_ticks = counters[counter + 1]
	return true


## Used by reference tests and only on the exceptional runtime path. Restoring the
## requested last acknowledged generation also works if a newer response was rejected.
func history_snapshot() -> Array:
	if _kernel == null or _last_tick == 0:
		return []
	var out: Array = _kernel.call(&"field_motion_history", _last_tick)
	return out


func stop(world: SimWorld) -> void:
	if _kernel == null:
		return
	var had_history := _last_tick > 0
	if had_history and not _restore(world, history_snapshot()):
		world.report("Field motion history contract lost at tick %d" % world.tick)
	_kernel = null


static func _restore(world: SimWorld, snapshot: Array) -> bool:
	if (
		snapshot.size() != 2
		or not snapshot[0] is PackedInt64Array
		or not snapshot[1] is PackedVector2Array
	):
		return false
	var ids: PackedInt64Array = snapshot[0]
	var history: PackedVector2Array = snapshot[1]
	if history.size() != VECTOR_STRIDE * ids.size():
		return false
	var row := 0
	for unit in world.units:
		while row < ids.size() and ids[row] < unit.id:
			row += 1
		if row == ids.size():
			break
		if ids[row] == unit.id:
			unit.push_carry = history[VECTOR_STRIDE * row]
			unit.push_later = history[VECTOR_STRIDE * row + 1]
			unit.push_last = history[VECTOR_STRIDE * row + 2]
	return true
