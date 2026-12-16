class_name SimPathProbe
extends RefCounted
## What actually ran a battle's simulation over a window: GDScript, C++ or both ("mixed").
## A loaded library proves nothing (docs/performance/ROADMAP_SIEGE_CPP.md): the probe reads
## what the world used and the work counters of the native parts between two samples.
##
## A versioned full owner publishes its counter only alongside the presented simulation
## state. A missing, refused or discontinuous window can never establish the "cpp" path.

const GDSCRIPT: String = "gdscript"
const CPP: String = "cpp"
const MIXED: String = "mixed"


## Counters of [param world]. Read only while the runner is idle (SimRunner.is_ready()).
static func sample(world: SimWorld) -> Dictionary:
	var batch := world.soldier_batch
	var mirror := world.grid.target_mirror
	return {
		"world": world.get_instance_id(),
		"tick": world.tick,
		"generation": world.cpp_generation,
		"applied": world.cpp_ticks,
		"refused": world.cpp_failed,
		"owner": world.cpp_owner.get_instance_id() if world.cpp_owner != null else 0,
		"separation": world.native != null,
		"batch": batch != null,
		"batch_calls": batch.calls if batch != null else 0,
		"batch_stepped": batch.stepped if batch != null else 0,
		"batch_handed_back": batch.handed_back if batch != null else 0,
		"search": mirror != null and mirror.searches,
		"search_calls": mirror.calls if mirror != null else 0,
		"search_fallbacks": mirror.fallbacks if mirror != null else 0,
	}


## The path between two samples of the same world (else of the last world only).
static func verdict(first: Dictionary, last: Dictionary) -> Dictionary:
	var same: bool = first.get("world") is int and first.get("world") == last.get("world")
	var base := first if same else {}
	var separation := (
		DataConvert.to_bool(last.get("separation"))
		and (not same or DataConvert.to_bool(first.get("separation")))
	)
	var stepped := _delta(base, last, "batch_stepped")
	var handed := _delta(base, last, "batch_handed_back")
	var searched := _delta(base, last, "search_calls")
	# Squads the kernel does not take (walls, attack orders, a siege) never reach its counters:
	# a working batch still leaves soldiers to UnitAI, so it is "mixed", not "cpp".
	var soldiers := GDSCRIPT
	if DataConvert.to_bool(last.get("batch")) and stepped > 0:
		soldiers = MIXED
	var search := GDSCRIPT
	if DataConvert.to_bool(last.get("search")) and searched > 0:
		search = MIXED
	var native := separation or soldiers != GDSCRIPT or search != GDSCRIPT
	var applied := _applied(base, last)
	var whole := (
		applied > 0
		and applied == _delta(base, last, "tick")
		and not DataConvert.to_bool(base.get("refused"))
		and not DataConvert.to_bool(last.get("refused"))
	)
	if whole:
		soldiers = CPP
		search = CPP
		separation = true
	var partial := native or applied > 0 or DataConvert.to_bool(last.get("refused"))
	var route := MIXED if partial else GDSCRIPT
	return {
		"sim_path": CPP if whole else route,
		"sim_cpp_ticks": applied,
		"sim_separation": CPP if separation else GDSCRIPT,
		"sim_soldiers": soldiers,
		"sim_target_search": search,
		"sim_batch_stepped": stepped,
		"sim_batch_handed_back": handed,
		"sim_search_calls": searched,
		"sim_search_fallbacks": _delta(base, last, "search_fallbacks"),
	}


## What this build carries (not what ran): libraries, versions, opt-in switches.
static func build_facts() -> Dictionary:
	return {
		"native_kernels_loaded": NativeBridge.available(),
		"native_kernels_version": NativeBridge.VERSION,
		"native_targets_loaded": ClassDB.class_exists(TargetMirror.CLASS),
		"native_targets_version": TargetMirror.VERSION,
		"native_search_enabled": TargetMirror.enabled,
		"native_battle_class": ClassDB.class_exists(&"NativeBattle"),
		"build_commit": BuildIdentity.commit(),
		"native_library": BuildIdentity.native(),
	}


static func _delta(first: Dictionary, last: Dictionary, key: String) -> int:
	return maxi(0, DataConvert.to_int(last.get(key)) - DataConvert.to_int(first.get(key)))


## IDs are 64-bit: converting them through float can collapse adjacent Godot IDs.
static func _applied(first: Dictionary, last: Dictionary) -> int:
	if (
		not first.get("world") is int
		or first.get("world") == 0
		or DataConvert.to_int(first.get("generation")) <= 0
		or first.get("generation") != last.get("generation")
		or not first.get("owner") is int
		or first.get("owner") == 0
		or first.get("owner") != last.get("owner")
		or DataConvert.to_int(first.get("applied")) < 0
		or first.get("applied") != first.get("tick")
		or last.get("applied") != last.get("tick")
	):
		return 0
	return _delta(first, last, "applied")
