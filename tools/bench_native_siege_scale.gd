extends SceneTree
## Native headless scale regression, not a shipped campaign or rendered FPS test.
## godot --headless --path . -s res://tools/bench_native_siege_scale.gd --
##   [--count=2500,6000] [--ticks=1200] [--batch=20] [--warmup=100] [--display]
## Use identical build/config/machine, alternate runs; compare the proof lines first.
## --display attaches/drains the real display feed without drawing anything.
## --projected-proof hashes positions, remembered cells and ordered grid queries
## at the same checkpoints, outside the timed job.
## Optional --trace-prefix=/tmp/grid_battle saves sampled live actor coordinates
## outside the measured job (a diagnostic spatial-grid trace).
const SIEGE: String = "union_siege"
const PROOF = preload("res://src/core/siege_proof.gd")

var _counts := PackedInt32Array([2500, 6000])
var _ticks: int = 1200
var _batch: int = 20
var _warmup: int = 100
var _trace_prefix: String = ""
var _display: bool = false
var _projected_proof: bool = false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--count="):
			_counts.clear()
			for item in arg.trim_prefix("--count=").split(","):
				_counts.append(item.to_int())
		elif arg.begins_with("--ticks="):
			_ticks = arg.trim_prefix("--ticks=").to_int()
		elif arg.begins_with("--batch="):
			_batch = arg.trim_prefix("--batch=").to_int()
		elif arg.begins_with("--warmup="):
			_warmup = arg.trim_prefix("--warmup=").to_int()
		elif arg == "--projected-proof":
			_projected_proof = true
		elif arg == "--display":
			_display = true
		elif arg.begins_with("--trace-prefix="):
			_trace_prefix = arg.trim_prefix("--trace-prefix=")
	if _counts.is_empty() or _batch < 1 or _batch > 100 or _warmup < 60 or _ticks < _warmup + 120:
		printerr("Invalid benchmark arguments")
		quit(2)
		return
	print(
		(
			(
				"machine=%s os=%s cores=%d godot=%s headless=true debug=%s"
				+ " batch=%d warmup=%d ticks=%d display=%s"
			)
			% [
				OS.get_processor_name(),
				OS.get_name(),
				OS.get_processor_count(),
				Engine.get_version_info().string,
				OS.is_debug_build(),
				_batch,
				_warmup,
				_ticks,
				_display
			]
		)
	)
	for n: int in _counts:
		if (
			n < 64
			or n > ScriptedBattle.MAX_CROWD
			or not _run(GameDB.load_default(SimWorld.TICK_RATE), n)
		):
			quit(2)
			return
	quit()


func _run(db: GameDB, count: int) -> bool:
	var runner := _make(db, count)
	if runner == null:
		return false
	var ticks := PackedInt64Array()
	var handovers := PackedInt64Array()
	var drains := PackedInt64Array()
	var trace: FileAccess = _open_trace(count)
	if (not _trace_prefix.is_empty() and trace == null) or not _proof(runner.world, count):
		return false
	var peak := runner.world.units.size()
	var deaths := 0
	var events_count := 0
	var measured := 0
	_trace(trace, runner.world)
	while runner.world.tick < _ticks and runner.live.winner == SimWorld.NO_WINNER:
		var prior := runner.world.tick
		# Do not straddle warmup and checkpoint boundaries.
		var next := mini(_ticks, prior + _batch)
		if prior < _warmup:
			next = mini(next, _warmup)
		next = mini(next, (prior / 100 + 1) * 100)
		runner.start(next - prior)
		var events := runner.collect()
		var world := runner.world
		if _display and runner.last_tick_count > 0 and runner.live.stopped.is_empty():
			var drain_start := Time.get_ticks_usec()
			events.append_array(runner.live.take_display(world))
			if prior >= _warmup:
				drains.append(Time.get_ticks_usec() - drain_start)
		if runner.last_tick_count == 0 or not runner.live.stopped.is_empty():
			printerr("native stopped at %d: %s" % [world.tick, runner.live.stopped])
			return false
		peak = maxi(peak, world.units.size())
		for event: SimEvent in events:
			if event.type == SimEvent.Type.DIED:
				deaths += 1
		events_count += events.size()
		if prior >= _warmup:
			var sim_total := 0
			for usec: int in runner.last_ticks_usec:
				sim_total += usec
				ticks.append(usec)
			handovers.append(maxi(0, runner.last_job_usec - sim_total))
			measured += runner.last_tick_count
		_trace(trace, world)
		if (
			world.tick % 100 == 0
			or world.tick == _ticks
			or runner.live.winner != SimWorld.NO_WINNER
		):
			if not _proof(world, count):
				return false
	if trace != null:
		trace.close()
	if not _complete(runner, _ticks, measured, count, peak):
		return false
	print(
		(
			(
				"fixture target=%d peak_live=%d final_live=%d native_ticks=%d measured_ticks=%d"
				+ " events=%d deaths=%d dropped_orders=%d winner=%d owner_abi=%d"
			)
			% [
				count,
				peak,
				runner.world.units.size(),
				runner.world.cpp_ticks,
				measured,
				events_count,
				deaths,
				runner.live.dropped,
				runner.live.winner,
				runner.world.cpp_owner._native.call(&"owner_version")
			]
		)
	)
	_report("simulation_per_tick_us", ticks)
	_report("handover_per_job_us", handovers)
	if _display:
		_report("display_drain_per_job_us", drains)
	return true


func _proof(world: SimWorld, count: int) -> bool:
	var proof := PROOF.claim(world)
	print("proof target=%d t=%d %s" % [count, world.tick, proof])
	return not proof.is_empty() and (not _projected_proof or _proof_projection(world, count))


func _proof_projection(world: SimWorld, count: int) -> bool:
	var rows := PackedFloat64Array()
	for unit: SimUnit in world.units:
		if unit.grid_cell != world.grid.cell_for(unit.pos):
			printerr("unit %d is not in its projected cell at %d" % [unit.id, world.tick])
			return false
		rows.append_array(
			[
				unit.id,
				unit.pos.x,
				unit.pos.y,
				unit.prev_pos.x,
				unit.prev_pos.y,
				unit.velocity.x,
				unit.velocity.y,
				unit.grid_cell.x,
				unit.grid_cell.y
			]
		)
	var ordered: Array[SimUnit] = []
	# Extra room for arrivals and withdrawals outside the dense playfield.
	world.grid.query_radius(world.bounds.get_center(), world.bounds.size.length() * 2.0, ordered)
	if ordered.size() != world.units.size():
		printerr("projection grid query differs from the world count at %d" % world.tick)
		return false
	var order := PackedInt32Array()
	var seen: Dictionary[int, bool] = {}
	for unit in ordered:
		if seen.has(unit.id) or world.get_unit(unit.id) != unit:
			printerr("duplicate or stale projected grid member %d at %d" % [unit.id, world.tick])
			return false
		seen[unit.id] = true
		order.append(unit.id)
	var digest := HashingContext.new()
	if (
		digest.start(HashingContext.HASH_SHA256) != OK
		or digest.update(rows.to_byte_array()) != OK
		or digest.update(order.to_byte_array()) != OK
	):
		return false
	print("projected target=%d t=%d %s" % [count, world.tick, digest.finish().hex_encode()])
	return true


func _complete(runner: SimRunner, goal: int, measured: int, count: int, peak: int) -> bool:
	# An early terminal condition is real, but insufficient for this fixed-load regression.
	var world := runner.world
	if (
		world.cpp_ticks != world.tick
		or world.tick != goal
		or measured != goal - _warmup
		or runner.live.dropped != 0
		or peak < count
		or PROOF.claim(world).is_empty()
	):
		printerr(
			(
				"incomplete native fixture: ticks=%d/%d peak=%d/%d measured=%d dropped=%d"
				% [world.cpp_ticks, goal, peak, count, measured, runner.live.dropped]
			)
		)
		return false
	return true


func _report(label: String, values: PackedInt64Array) -> void:
	values.sort()
	var total: int = 0
	for v: int in values:
		total += v
	print(
		(
			"%s samples=%d mean=%.1f p50=%d p95=%d p99=%d max=%d"
			% [
				label,
				values.size(),
				float(total) / values.size(),
				_quantile(values, 0.50),
				_quantile(values, 0.95),
				_quantile(values, 0.99),
				values[-1]
			]
		)
	)


func _quantile(values: PackedInt64Array, q: float) -> int:
	return values[clampi(ceili(q * values.size()) - 1, 0, values.size() - 1)]


func _open_trace(count: int) -> FileAccess:
	if _trace_prefix.is_empty():
		return null
	var output := FileAccess.open("%s_%d.csv" % [_trace_prefix, count], FileAccess.WRITE)
	if output != null:
		output.store_line("tick,id,team,x,y")
	return output


func _trace(output: FileAccess, world: SimWorld) -> void:
	if output == null:
		return
	for u: SimUnit in world.units:
		output.store_line("%d,%d,%d,%.5f,%.5f" % [world.tick, u.id, u.team, u.pos.x, u.pos.y])


func _make(db: GameDB, count: int) -> SimRunner:
	var calendar: Array = (db.story.nodes[SIEGE]["calendar"] as Array).duplicate()
	var marches: Array = []
	for side: String in ["east", "north", "west", "south"]:
		marches.append({"at": 3, "from": side, "kind": "militia", "men": count / 4})
	calendar[-1] = {
		"day": 8,
		"clock": 120,
		"vanguard": 100,
		"crowd": count,
		"exit_at": 2,
		"share": 25,
		"grace": 60,
		"residents": 2,
		"marches": marches
	}
	db.story.nodes[SIEGE]["calendar"] = calendar
	var profile := StoryProfile.new()
	while profile.decline(db.story, profile.prologue_scene(db.story)):
		pass
	var state := profile.prepare(db, SIEGE)
	while state.day < 8:
		SceneCalendar.rest(state)
		state.advance()
	if not CampaignBattle.begin(state, false):
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var runner := SimRunner.new(world, false)
	if not runner.begin_defense(state, 71329):
		print("refused: " + SimRoute.refusal(world, true))
		return null
	if _display and not runner.live.enable_display(world):
		printerr("native refused the display feed")
		return null
	return runner
