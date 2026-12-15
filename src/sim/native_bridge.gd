class_name NativeBridge
extends RefCounted
## The boundary to the C++ kernels of native/ (GDExtension "NativeKernels",
## docs/CPP_MODULES.md). One call per phase and tick, data in packed arrays; the GDScript
## versions stay the reference and the fallback: without the library (a platform it was not
## built for, an agent without a compiler) the game runs the same battles on GDScript.

const CLASS: StringName = &"NativeKernels"
## What the GDScript references compute now (NativeKernels.version in native/src). A library
## built from older sources would part from them: it is not used.
const VERSION: int = 2
## Bits of the per-body flags handed to the separation kernel.
const ALIVE: int = 1
const LOOKS: int = 2  ## looks for overlaps this tick (a mover on its tick)
const SETTLED: int = 4
const SLIPS: int = 8  ## a civilian: neither pushes nor is pushed

## Switched off by tests to run the GDScript reference. Read when a world is created.
static var enabled: bool = true
## 0: serial, 1: force helper for comparisons, 2: adapt to dense workloads.
static var separation_execution: int = 0

var _kernels: Object
## Buffers reused every tick (one bridge per world: two worlds never share them).
var _positions := PackedVector2Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()
var _ids := PackedInt64Array()
var _flags := PackedByteArray()


## The bridge of a new world, or null when the library is missing or switched off.
static func create() -> NativeBridge:
	if not enabled or not ClassDB.class_exists(CLASS):
		return null
	var bridge := NativeBridge.new()
	bridge._kernels = ClassDB.instantiate(CLASS)
	if bridge._kernels == null:
		return null
	var built: int = bridge._kernels.call(&"version")
	if built != VERSION:
		return null
	if separation_execution != 0 and bridge._kernels.has_method(&"set_execution"):
		bridge._kernels.call(&"set_execution", separation_execution)
	return bridge


static func available() -> bool:
	return ClassDB.class_exists(CLASS)


## Movement.find_pushes in C++: the same pushes, bit for bit.
func separation_pushes(world: SimWorld, pushes: Array[Vector2]) -> bool:
	var count := _pack_bodies(world)
	var found: PackedVector2Array = _kernels.call(
		&"separation_pushes",
		_positions,
		_radii,
		_heights,
		_ids,
		_flags,
		world.max_body_radius,
		Movement.OVERLAP_TOLERANCE,
		Movement.MAX_PUSHES_PER_UNIT
	)
	if found.size() != count:
		world.report(
			"Native separation returned %d/%d bodies; using reference" % [found.size(), count]
		)
		return false
	pushes.resize(count)
	for i in count:
		pushes[i] = found[i]
	return true


## Adjacent members often share one definition. Reuse only its fields within that run,
## never across passes: even a same-sized world may have replaced or reordered its bodies.
## These buffers belong to the bridge. Rewrite every live slot before the synchronous call.
func _pack_bodies(world: SimWorld) -> int:
	var units := world.units
	var count := units.size()
	_positions.resize(count)
	_radii.resize(count)
	_heights.resize(count)
	_ids.resize(count)
	_flags.resize(count)
	var previous: UnitDef
	var radius := 0.0
	var flyer := false
	var special := false
	var tick := world.tick
	var settled := Movement.SETTLED_TICKS
	for i in count:
		var unit := units[i]
		var profile := unit.def
		if profile != previous:
			previous = profile
			radius = profile.radius
			flyer = profile.flyer
			special = profile.civilian or profile.champion
		_positions[i] = unit.pos
		_radii[i] = radius
		# The kernel compares height keys for equality only. Ground/rampart z is
		# nonnegative; the separate air band never changes gameplay or render z.
		_heights[i] = -unit.z - 1.0 if flyer else unit.z
		var id := unit.id
		_ids[i] = id
		var flags := 0
		if unit.is_alive():
			flags = ALIVE
			if unit.still_ticks >= settled:
				flags |= SETTLED
			elif (id + tick) % 2 == 0:
				flags |= LOOKS
			# Only civilians, champions and squeezing units can slip. The rule stays in Movement.
			if (special or unit.squeezing) and Movement.slips(world, unit):
				flags |= SLIPS
		_flags[i] = flags
	return count
