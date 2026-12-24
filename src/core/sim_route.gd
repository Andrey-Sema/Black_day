class_name SimRoute
extends RefCounted
## What actually ran the current battle's simulation, for the F9 report: plain GDScript,
## GDScript with some native modules, or the whole C++ core. Decided from the world's own
## work counters (SimPathProbe), never from the launch flag or a loaded library. When the
## C++ core was asked for and did not run (or stopped), the report names the first reason.
##
## Feed it only after SimRunner.collect() (the world is idle then): FrameHistory does.

const GDSCRIPT: String = "gdscript"
const MIXED: String = "gdscript_with_native_modules"
const CPP: String = "cpp_core"
const FLAG: String = "--experimental-native-assault"
const DEFENSE_FLAG: String = "--experimental-native-defense"
const SESSION_CLASS: StringName = &"NativeSiegeSession"
const WAITS: String = "Battle: C++ starts with the battle"
const OWNER_FAILED: String = "a previous C++ attempt failed on this world"

## Whether this run asked for the C++ core of an assault / of a defense. Tests override them.
var asked_assault: bool = OS.get_cmdline_user_args().has(FLAG)
var asked_defense: bool = OS.get_cmdline_user_args().has(DEFENSE_FLAG)
## Whether the current battle's own flag was given (set when a new battle is observed).
var requested: bool = false
var _battle: String = ""
var _runner_id: int = 0
var _first: Dictionary = {}
var _last: Dictionary = {}
var _admitted: bool = false
var _reason: String = ""
var _stopped: String = ""
## The latest window the counters proved entirely C++: a later stop (a new generation) must
## not erase the ticks the core had already applied.
var _confirmed: Dictionary = {}


## Samples the runner's world. A new runner starts a new battle window.
func observe(runner: SimRunner) -> void:
	if runner == null or runner.world == null:
		return
	if _runner_id != runner.get_instance_id():
		_runner_id = runner.get_instance_id()
		_first = SimPathProbe.sample(runner.world)
		_battle = kind(runner.world)
		requested = (
			(asked_defense if _battle == "defense" else asked_assault)
			or DataConvert.to_bool(runner.world.get_meta(&"require_native_act1", false))
			or DataConvert.to_bool(runner.world.get_meta(&"native_requested", false))
		)
		_admitted = runner.live != null
		_reason = "" if _admitted else refusal(runner.world, requested)
		_stopped = ""
		_confirmed = {}
	_last = SimPathProbe.sample(runner.world)
	var window := SimPathProbe.verdict(_first, _last)
	if str(window.sim_path) == SimPathProbe.CPP:
		_confirmed = window
	if runner.live != null and not runner.live.stopped.is_empty():
		_stopped = runner.live.stopped


## A route that observes [param runner] from now on (a measured window, BenchRun).
static func started(runner: SimRunner) -> SimRoute:
	var route := SimRoute.new()
	route.observe(runner)
	return route


## The C++ core over the window since the first observe: asked for, admitted, its state and
## the reason for any fallback to GDScript ("" when every tick ran in C++).
func window_notes(runner: SimRunner) -> Dictionary:
	observe(runner)
	var out := report()
	if out.is_empty():
		return {}
	return {
		"cpp_core_requested": out.cpp_core_requested,
		"cpp_core_admitted": out.cpp_core_admitted,
		"cpp_core_status": out.cpp_core_status,
		"cpp_core_reason": str(out.get("cpp_core_reason", "")),
	}


## The report section; empty before the first battle was observed.
func report() -> Dictionary:
	if _first.is_empty():
		return {}
	var verdict := SimPathProbe.verdict(_first, _last)
	var observed := maxi(0, DataConvert.to_int(_last.tick) - DataConvert.to_int(_first.tick))
	var cpp_ticks := DataConvert.to_int(verdict.sim_cpp_ticks)
	if str(verdict.sim_path) != SimPathProbe.CPP and not _confirmed.is_empty():
		cpp_ticks = DataConvert.to_int(_confirmed.sim_cpp_ticks)
		if cpp_ticks == observed:
			verdict = _confirmed
	var path := str(verdict.sim_path)
	var mode := GDSCRIPT
	if path == SimPathProbe.CPP:
		mode = CPP
	elif path == SimPathProbe.MIXED:
		mode = MIXED
	var out := {
		"mode": mode,
		"battle": _battle,
		"cpp_core_requested": requested,
		"cpp_core_admitted": _admitted,
		"cpp_ticks": cpp_ticks,
		"ticks_observed": observed,
		"from_tick": DataConvert.to_int(_first.tick),
		"to_tick": DataConvert.to_int(_last.tick),
		"modules":
		{
			"separation": verdict.sim_separation,
			"soldiers": verdict.sim_soldiers,
			"target_search": verdict.sim_target_search,
		},
		"counters":
		{
			"batch_stepped": verdict.sim_batch_stepped,
			"batch_handed_back": verdict.sim_batch_handed_back,
			"search_calls": verdict.sim_search_calls,
			"search_fallbacks": verdict.sim_search_fallbacks,
		},
		"build": SimPathProbe.build_facts(),
	}
	if not _stopped.is_empty():
		out["cpp_core_status"] = "stopped"
		out["cpp_core_reason"] = _stopped
	elif _admitted and mode == CPP:
		out["cpp_core_status"] = "running"
	elif _admitted:
		# Admitted, yet the counters do not show every observed tick in C++.
		out["cpp_core_status"] = "unconfirmed"
		out["cpp_core_reason"] = "the owner did not report every observed tick as applied"
	else:
		out["cpp_core_status"] = "not_running"
		out["cpp_core_reason"] = _reason
	return out


## The debug overlay names the admitted owner, not a launch flag.
static func owner_label(world: SimWorld) -> String:
	var admitted := world.cpp_owner != null
	if admitted and not world.cpp_failed:
		return "Battle: C++"
	if not admitted and DataConvert.to_bool(world.get_meta(&"native_waits", false)):
		return WAITS
	var required := DataConvert.to_bool(world.get_meta(&"require_native_act1", false))
	var reason := str(world.get_meta(&"native_refusal", ""))
	if reason.is_empty():
		reason = OWNER_FAILED if admitted else refusal(world, required)
	# A failed owner does not roll back to script, even when strict mode is off.
	if admitted or required:
		return "Battle: stopped (%s)" % reason
	return "Battle: GDScript (%s)" % reason


## Why a battle starting from [param world] did not get the C++ owner: the first failed
## condition in the order SiegeLive.open and SiegeSession._open check them. Reads only.
static func refusal(world: SimWorld, asked: bool) -> String:
	var battle := kind(world)
	if not asked:
		var flag := DEFENSE_FLAG if battle == "defense" else FLAG
		return "not requested: the C++ core was not enabled (%s)" % flag
	if not NativeBridge.enabled:
		return "native code switched off (--no-native)"
	if not NativeBridge.available():
		return "native library not loaded (no library for this platform)"
	if not ClassDB.class_exists(SESSION_CLASS):
		return "the native library has no %s" % SESSION_CLASS
	var built := _session_version()
	if built != SiegeSession.VERSION:
		return "native owner version %d, the game expects %d" % [built, SiegeSession.VERSION]
	if battle == "other":
		return "not a campaign siege: only a fresh story assault or defense runs in C++"
	if world.tick != 0:
		return "resumed at tick %d: a battle in progress continues on GDScript" % world.tick
	if world.squads.is_empty():
		return "nobody stands in the battle: %s" % " · ".join(world.diagnostics.slice(-2))
	if world.cpp_failed:
		return OWNER_FAILED
	return "the owner's admission checks refused this battle: %s" % SiegeRefusal.text()


## "assault", "defense" or "other", as BattleSession picks the owner to admit.
static func kind(world: SimWorld) -> String:
	if world.assault_player != null and world.siege != null:
		return "assault"
	if world.assault_player == null and world.commander != null:
		return "defense"
	return "other"


static func _session_version() -> int:
	var kernel: Object = ClassDB.instantiate(SESSION_CLASS)
	if kernel == null:
		return -1
	var built := -1
	if kernel.has_method(&"owner_version"):
		built = DataConvert.to_int(kernel.call(&"owner_version"))
	if not kernel is RefCounted:
		kernel.free()
	return built
