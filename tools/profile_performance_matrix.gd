extends SceneTree
## Fixed, exact-count CPU baseline through SimWorld.step. No rendering is measured here.
## godot --headless -s res://tools/profile_performance_matrix.gd -- --repeat=5

const COUNTS: PackedInt32Array = [0, 150, 300, 600, 900, 1200, 1800, 2400]
const ARMS: Array[StringName] = [&"swordsman", &"pikeman", &"arquebusier", &"gendarme"]
const SEED: int = 71

var _warmup: int = 24
var _ticks: int = 56
var _repeat: int = 5
var _units: int = -1
var _formation: String = ""
var _mode: String = "default"
var _cache_probe: bool = false
var _modes: PackedStringArray = []
var _phase: Dictionary[StringName, Array] = {}
var _last: int = 0
var _phase_sum: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			_units = arg.trim_prefix("--units=").to_int()
		elif arg.begins_with("--formation="):
			_formation = arg.trim_prefix("--formation=")
		elif arg.begins_with("--mode="):
			_mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--modes="):
			_modes = arg.trim_prefix("--modes=").split(",", false)
		elif arg.begins_with("--repeat="):
			_repeat = maxi(1, arg.trim_prefix("--repeat=").to_int())
		elif arg == "--cache-probe":
			_cache_probe = true
		elif arg.begins_with("--warmup="):
			_warmup = maxi(1, arg.trim_prefix("--warmup=").to_int())
		elif arg.begins_with("--ticks="):
			_ticks = maxi(10, arg.trim_prefix("--ticks=").to_int())
	if (
		_units < -1
		or _units > 2400
		or (
			not _formation.is_empty()
			and (
				_formation
				not in [
					"spread",
					"dense",
					"siege",
					"guard",
				]
			)
		)
	):
		push_error("Invalid fixture size or formation")
		quit(2)
		return
	if _modes.is_empty():
		_modes.append(_mode)
	for kind in _modes:
		if kind not in ["default", "cache", "script", "native", "simd", "workers", "auto"]:
			push_error("Invalid native mode: " + kind)
			quit(2)
			return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	print(
		(
			"MATRIX_CONFIG "
			+ (
				JSON
				. stringify(
					{
						"godot": Engine.get_version_info()["string"],
						"debug": OS.is_debug_build(),
						"editor": OS.has_feature("editor"),
						"template": OS.has_feature("template"),
						"release": OS.has_feature("release"),
						"cache_probe": _cache_probe,
						"os": OS.get_name(),
						"cpu": OS.get_processor_name(),
						"display": DisplayServer.get_name(),
						"seed": SEED,
						"warmup": _warmup,
						"samples": _ticks,
						"tick_hz": SimWorld.TICK_RATE,
					}
				)
			)
		)
	)
	var watched: Dictionary[String, int] = {}
	for run in _repeat:
		for n: int in COUNTS if _units == -1 else PackedInt32Array([_units]):
			var modes := _modes.duplicate()
			if run % 2 == 1:
				modes.reverse()
			for mode in modes:
				_mode = mode
				NativeBridge.enabled = mode != "script"
				TargetMirror.enabled = mode in ["native", "simd"]
				TargetMirror.simd = mode == "simd"
				NativeBridge.separation_execution = (
					1 if mode == "workers" else (2 if mode == "auto" else 0)
				)
				for layout: String in (
					["spread", "dense"] if _formation.is_empty() else [_formation]
				):
					if not _measure(db, n, layout, run, watched):
						quit(1)
						return
	quit()


func _measure(
	db: GameDB, n: int, layout: String, run: int, watched: Dictionary[String, int]
) -> bool:
	var world := fixture(db, n, layout)
	world.grid.opponent_cache_enabled = _mode == "cache"
	world.grid.opponent_cache_profile = _cache_probe
	if world.units.size() != n or (TargetMirror.enabled and world.grid.target_mirror == null):
		push_error("Missing combatants or requested GDExtension mode")
		return false
	var corpses_at_start := world.corpses.size()
	for i in _warmup:
		world.step()
	var warm_count := world.units.size()
	world.grid.opponent_cache_hits = 0
	world.grid.opponent_cache_misses = 0
	world.grid.opponent_cache_resets = 0
	_phase.clear()
	var durations: PackedInt64Array = []
	var wall: PackedInt64Array = []
	var phase_hook := Callable(self, "_record")
	for i in _ticks:
		_phase_sum = 0
		var start := Time.get_ticks_usec()
		_last = start
		world.step(phase_hook)
		var stop := Time.get_ticks_usec()
		durations.append(_phase_sum + stop - _last)
		wall.append(stop - start)
	var checksum := world.checksum()
	var key := "%d/%s" % [n, layout]
	if watched.has(key) and watched[key] != checksum:
		push_error("Simulation checksum divergence: " + key + " mode=" + _mode)
		return false
	watched[key] = checksum
	var phases := {}
	for phase in _phase:
		phases[phase] = _stats(PackedInt64Array(_phase[phase]))
	print(
		(
			"MATRIX_ROW "
			+ (
				JSON
				. stringify(
					{
						"fighters": n,
						"after_warmup": warm_count,
						"survivors": world.units.size(),
						"squads": world.squads.size(),
						"layout": layout,
						"repeat": run + 1,
						"mode": _mode,
						"native_loaded": world.native != null,
						"cache_hits": world.grid.opponent_cache_hits,
						"cache_misses": world.grid.opponent_cache_misses,
						"cache_resets": world.grid.opponent_cache_resets,
						"checksum": checksum,
						"tick": _stats(durations),
						"instrumented_wall": _stats(wall),
						"phase": phases,
						"corpses_start": corpses_at_start,
						"corpses_end": world.corpses.size(),
						"target_calls":
						world.grid.target_mirror.calls if world.grid.target_mirror != null else 0,
						"godot_static_bytes": Performance.get_monitor(Performance.MEMORY_STATIC),
						"godot_static_peak_bytes":
						Performance.get_monitor(Performance.MEMORY_STATIC_MAX),
					}
				)
			)
		)
	)
	if _cache_probe and _mode == "cache":
		return _probe_static_target_search(world, n, layout)
	return true


## Narrow-loop control, not an end-to-end timing: use real post-combat states and the same
## targets in both modes, but no movement/invalidations occur within each pass.
func _probe_static_target_search(world: SimWorld, n: int, layout: String) -> bool:
	var reference: PackedInt32Array = []
	for pair in 5:
		var order := [false, true] if pair % 2 == 0 else [true, false]
		for use_cache: bool in order:
			world.grid.opponent_cache_enabled = false
			world.grid.opponent_cache_enabled = use_cache
			world.grid.opponent_cache_profile = false
			var scratch: Array[SimUnit] = []
			var choices := PackedInt32Array()
			choices.resize(world.units.size())
			var start := Time.get_ticks_usec()
			for i in world.units.size():
				var unit := world.units[i]
				var reach := (
					UnitAI.BACKUP_REACH + unit.def.radius
					if unit.def.is_ranged()
					else unit.def.attack_range + unit.def.radius + world.max_radius + UnitAI.LEASH
				)
				var other := UnitAI._nearest_in_grid_reference(world, unit, reach, scratch)
				choices[i] = other.id if other != null else -1
			var elapsed := Time.get_ticks_usec() - start
			if not reference.is_empty() and reference != choices:
				push_error("Static target search mismatch")
				return false
			reference = choices
			print(
				"M03_STATIC_SEARCH ",
				(
					JSON
					. stringify(
						{
							"fighters": n,
							"layout": layout,
							"pair": pair + 1,
							"queries": choices.size(),
							"cache": use_cache,
							"elapsed_us": elapsed,
						}
					)
				)
			)
	return true


func _record(phase: StringName) -> void:
	var elapsed := Time.get_ticks_usec() - _last
	if not _phase.has(phase):
		var fresh: Array[int] = []
		_phase[phase] = fresh
	var samples: Array[int] = _phase[phase]
	samples.append(elapsed)
	_phase_sum += elapsed
	_last = Time.get_ticks_usec()


static func _stats(data: PackedInt64Array) -> Dictionary:
	data.sort()
	var n := data.size()
	var sum: int = 0
	for value in data:
		sum += value
	return {
		"mean_us": float(sum) / n,
		"p50_us": data[ceili(n * 0.50) - 1],
		"p95_us": data[ceili(n * 0.95) - 1],
		"p99_us": data[ceili(n * 0.99) - 1],
	}


static func fixture(db: GameDB, count: int, layout: String) -> SimWorld:
	var siege_like := layout == "siege"
	var area := BattleSetup.FIELD if siege_like else Rect2(-4800, -4200, 9600, 8400)
	var world := SimWorld.new(db, SEED, area)
	if layout == "guard":
		world.morale = BattleMorale.new()
	if siege_like:
		SiegeSetup.install(world, false)
	for side in 2:
		var left := count / 2 if side == 0 else count - count / 2
		var k := 0
		var facing := Vector2.RIGHT if side == 0 else Vector2.LEFT
		while left > 0:
			var kind := ARMS[k % ARMS.size()]
			var anchor := _anchor(world, layout, side, k)
			var squad := world.spawn_squad(kind, side, anchor, facing, left)
			left -= squad.members.size()
			k += 1
			if layout == "guard" and side == 0:
				squad.stance = SimSquad.Stance.DEFENSIVE
		if layout != "guard" or side != 0:
			world.set_team_advance(side, facing.x)
	return world


static func _anchor(world: SimWorld, layout: String, side: int, k: int) -> Vector2:
	var sign_x := -1.0 if side == 0 else 1.0
	match layout:
		"spread", "guard":
			return Vector2(sign_x * (270 + (k / 28) * 170), (k % 28 - 13.5) * 154)
		"dense":
			return Vector2(sign_x * (55 + (k / 23) * 51), (k % 23 - 11.0) * 46)
		_:
			var fort := world.siege.fortress
			return Vector2(fort.x + sign_x * (125 + (k / 12) * 52), 55.0 + (k % 12) * 45.0)
