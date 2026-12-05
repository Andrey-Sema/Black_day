extends SceneTree
## Headless C++ A/B in the real lower route. 0 uses original Ridge Pass (224 fighters).
## 600/1200 use the same world plus artificial two-sided reinforcements and one open gate.
## godot --headless -s tools/profile_story_assault.gd -- --units=0,600,1200 --repeats=3
## --works=18 adds legal experimental wall placements for fortified-lane stress.
## For a real approach-to-wall window: --units=0 --warmup=980 --ticks=300
## Times are step wall-clock, not FPS. Probe runs keep logic and orders intact.

const STRESS_KINDS: Array[StringName] = [&"swordsman", &"pikeman", &"archer", &"arquebusier"]
const MODES: PackedStringArray = ["default", "native", "script"]

var _phase_usec: Dictionary[StringName, Array] = {}
var _at: int = 0
var _seed := 71
var _warmup := 36
var _ticks := 120
var _works := 0


func _initialize() -> void:
	var counts := PackedStringArray(["0", "600", "1200"])
	var modes := MODES
	var repeats := 2
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--units="):
			counts = arg.trim_prefix("--units=").split(",", false)
		elif arg.begins_with("--modes="):
			modes = arg.trim_prefix("--modes=").split(",", false)
		elif arg.begins_with("--seed="):
			_seed = clampi(arg.trim_prefix("--seed=").to_int(), 0, CampaignState.MAX_SEED - 150)
		elif arg.begins_with("--works="):
			_works = clampi(arg.trim_prefix("--works=").to_int(), 0, 48)
		elif arg.begins_with("--warmup="):
			_warmup = clampi(arg.trim_prefix("--warmup=").to_int(), 0, 3200)
		elif arg.begins_with("--ticks="):
			_ticks = clampi(arg.trim_prefix("--ticks=").to_int(), 1, 1200)
		elif arg.begins_with("--repeats="):
			repeats = clampi(arg.trim_prefix("--repeats=").to_int(), 1, 10)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var failed := false
	for count in counts:
		var requested := count.to_int()
		if requested != 0 and requested not in range(224, 1601):
			printerr("Use 0 (stock) or a stress count from 224 to 1600.")
			failed = true
			continue
		var expected := -1
		for repeat in repeats:
			for j in modes.size():
				var mode := modes[(j + repeat) % modes.size()]
				if mode not in MODES and mode != "simd":
					printerr("Unknown mode: ", mode)
					failed = true
					continue
				var result := _run(db, requested, mode, repeat)
				print("ASSAULT_PERF ", JSON.stringify(result))
				var checksum := DataConvert.to_int(result.get("checksum"), -1)
				if result.has("error") or checksum < 0:
					failed = true
				elif expected < 0:
					expected = checksum
				elif expected != checksum:
					printerr("World mismatch: ", requested, " / ", mode, " / repeat ", repeat + 1)
					failed = true
	quit(int(failed or counts.is_empty() or modes.is_empty()))


func _run(db: GameDB, requested: int, mode: String, repeat: int) -> Dictionary:
	NativeBridge.enabled = mode != "script"
	TargetMirror.enabled = mode in ["native", "simd"]
	TargetMirror.simd = mode == "simd"
	NativeBridge.separation_execution = 0
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	if state == null:
		return {"error": "could not prepare mission"}
	state.seed_value = _seed
	if not CampaignBattle.begin(state, false):
		return {"error": "could not start mission"}
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	if world.assault_player == null:
		return {"error": "mission did not rebuild an assault"}
	if (
		(mode != "script" and world.native == null)
		or (TargetMirror.enabled and world.grid.target_mirror == null)
	):
		return {"error": "requested native path is unavailable", "mode": mode}
	if requested > 0:
		_stress(world, requested)
	var initial := world.units.size()
	_add_works(world)
	var initial_works := world.siege.works.walls.size()
	var gate := world.siege.fortress.gate_index
	_orders(world, gate)
	for i in _warmup:
		if world.get_winner() != SimWorld.NO_WINNER:
			break
		world.step()
	var sample_units := world.units.size()
	var samples: Array[int] = []
	_phase_usec.clear()
	while world.get_winner() == SimWorld.NO_WINNER and samples.size() < _ticks:
		var start := Time.get_ticks_usec()
		_at = start
		world.step(_record)
		samples.append(Time.get_ticks_usec() - start)
	if samples.is_empty():
		return {"error": "no active battle samples", "requested": requested}
	var phases := {}
	for phase in _phase_usec:
		var values: Array[int] = _phase_usec[phase]
		phases[String(phase)] = _summary(values)
	var issues := world.validate()
	var problem := ""
	if initial_works < _works:
		problem = "could not place requested field works"
	elif not issues.is_empty():
		problem = "world invariants failed"
	var mirror := world.grid.target_mirror
	return (
		{
			"requested": requested,
			"initial": initial,
			"sample_units": sample_units,
			"end_units": world.units.size(),
			"mode": mode,
			"works": initial_works,
			"end_works": world.siege.works.walls.size(),
			"repeat": repeat + 1,
			"seed": _seed,
			"tick": world.tick,
			"samples": samples.size(),
			"target_queries": mirror.calls if mirror != null else 0,
			"target_fallbacks": mirror.fallbacks if mirror != null else 0,
			"checksum": world.checksum(),
			"result": _summary(samples),
			"phases": phases,
			"validation": Array(issues),
		}
		. merged({"error": problem} if not problem.is_empty() else {})
	)


func _orders(world: SimWorld, gate: int) -> void:
	for machine in world.siege.machines:
		var section := gate
		if machine.profile.mode == &"access":
			section -= world.siege.fortress.lane_stride
		var command := AssaultPlayerCommand.order_engine(1, machine.id, section)
		if command.validate(world).is_empty():
			world.queue_command(command)
	for squad in world.allied_squads(1):
		var command := AttackMoveCommand.create(
			1, PackedInt32Array([squad.id]), world.siege.keep.point
		)
		world.queue_command(command)


func _stress(world: SimWorld, requested: int) -> void:
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var needed := maxi(0, requested - world.units.size())
	# Synthetic combat pressure near an already open front gate; this is not a legal roster.
	gate.leaves_open = true
	var count_per_side: Array[int] = [needed / 2, needed - needed / 2]
	var court := wall.courtyard_bounds()
	var files := floori((court.size.y - 140.0) / 105.0)
	for team in 2:
		var total := count_per_side[team]
		var group := 0
		while total > 0:
			var def := world.db.get_unit(STRESS_KINDS[group % STRESS_KINDS.size()])
			var fit := mini(def.squad_size, total)
			var facing := Vector2.RIGHT if team == 0 else Vector2.LEFT
			var point := Vector2(
				wall.x - facing.x * (68.0 + 100.0 * (group / files)),
				court.position.y + 70.0 + 105.0 * (group % files)
			)
			var squad := world.spawn_squad(def.id, team, point, facing, fit)
			squad.stance = SimSquad.Stance.HOLD_GROUND
			total -= fit
			group += 1


func _add_works(world: SimWorld) -> void:
	var wall := world.siege.fortress
	var field := world.bounds
	var work := world.siege.works
	for i in 80:
		if work.walls.size() >= _works:
			return
		var col := i / 8
		var row := i % 8
		var x := wall.x + 116.0 + float(col) * 110.0
		var y := field.position.y + (float(row) + 0.5) * field.size.y / 8.0
		var at := Vector2(x, y)
		work.build_wall(at, (row + col) % 2 == 1)


func _record(phase: StringName) -> void:
	var now := Time.get_ticks_usec()
	if not _phase_usec.has(phase):
		var fresh: Array[int] = []
		_phase_usec[phase] = fresh
	var values: Array[int] = _phase_usec[phase]
	values.append(now - _at)
	_at = Time.get_ticks_usec()


static func _summary(values: Array[int]) -> Dictionary:
	values.sort()
	var sum := 0
	for value in values:
		sum += value
	var count := values.size()
	return {
		"avg_ms": sum / 1000.0 / count,
		"p50_ms": values[ceili(count * 0.50) - 1] / 1000.0,
		"p95_ms": values[ceili(count * 0.95) - 1] / 1000.0,
		"p99_ms": values[ceili(count * 0.99) - 1] / 1000.0,
	}
