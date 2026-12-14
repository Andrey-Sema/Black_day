class_name SimPathProbe
extends RefCounted
## What actually ran a battle's simulation over a window: GDScript, C++ or both ("mixed").
## A loaded library proves nothing (docs/performance/ROADMAP_SIEGE_CPP.md): the probe reads
## what the world used and the work counters of the native parts between two samples.
##
## Today only parts of a tick can run in C++ (body separation, the field soldiers' squad
## kernel, the optional per-soldier target search); the rest of every tick is GDScript, so a
## window is "gdscript" or "mixed", never "cpp". A native path that runs whole ticks
## (NativeBattle) must report applied full ticks from the same world; only a window whose every
## tick it ran is "cpp". The current hybrid route reports zero full C++ ticks.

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
	var same := DataConvert.to_int(first.get("world")) == DataConvert.to_int(last.get("world"))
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
	return {
		"sim_path": MIXED if native else GDSCRIPT,
		"sim_cpp_ticks": 0,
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
	}


static func _delta(first: Dictionary, last: Dictionary, key: String) -> int:
	return maxi(0, DataConvert.to_int(last.get(key)) - DataConvert.to_int(first.get(key)))
