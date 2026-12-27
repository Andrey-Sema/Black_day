extends "res://tools/bench_native_siege_scale.gd"
## Diagnostic read-side pilot using the actual native scale fixture and display queue.
## Modes: audit (both queries on each frame, exact checks), old, packed.
## One timed representative hover per job. No drawing or compatibility projection removal.

var _mode: String = "audit"
var _samples: int = 0
var _fallbacks: int = 0
var _audited: int = 0
var _ground_kinds := PackedInt32Array([0, 0, 0, 0])
var _prepare_usec := PackedInt64Array()
var _query_usec := PackedInt64Array()
var _total_usec := PackedInt64Array()
var _old_usec := PackedInt64Array()
var _packed_usec := PackedInt64Array()
var _audit_prepare := PackedInt64Array()


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			_mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--count="):
			_counts = PackedInt32Array([arg.trim_prefix("--count=").to_int()])
	if _mode not in ["audit", "old", "packed"]:
		quit(2)
		return
	_display = true
	_projected_proof = true
	print("packed hover %s; display=true; one timed query/job, batch=20, warmup=100" % _mode)
	for count in _counts:
		if not _run_hover(count):
			quit(2)
			return
	quit()


func _run_hover(count: int) -> bool:
	var runner := _make(GameDB.load_default(SimWorld.TICK_RATE), count)
	if runner == null:
		return false
	var hover := PackedHover.new()
	var gap_view := PackedHover.new()
	var stats := _reset_samples()
	if not _proof(runner.world, count):
		return false
	var peak := runner.world.units.size()
	var events := 0
	var births := 0
	var deaths := 0
	for prior in range(0, _ticks, _batch):
		var prior_size := runner.world.units.size()
		runner.start(_batch)
		var messages := runner.collect()
		var world := runner.world
		messages.append_array(runner.live.take_display(world))
		if (
			not runner.live.stopped.is_empty()
			or runner.last_tick_count != _batch
			or world.cpp_ticks != prior + _batch
		):
			printerr("owner stopped: %s" % runner.live.stopped)
			return false
		events += messages.size()
		for e in messages:
			deaths += int(e.type == SimEvent.Type.DIED)
		if world.units.size() > prior_size:
			births += 1
		peak = maxi(peak, world.units.size())
		var measured := prior >= _warmup
		if measured:
			_measure_job(stats, runner)
		var point := _probe(world, prior / _batch)
		var team := (prior / _batch) % 2
		var alpha := float((prior / _batch) % 5) * 0.25
		var display := runner.live.display
		if (
			not _hover_job(world, display, hover, point, alpha, team, measured)
			or (_mode == "audit" and not _verify_queries(world, hover, prior, team))
		):
			return false
		if (
			world.tick % 100 == 0
			and (
				not _proof(world, count)
				or (
					_mode == "audit"
					and not _gap_check(world, display.latest(), gap_view, prior, team)
				)
			)
		):
			return false
	print(
		(
			"hover fixture target=%d peak=%d live=%d ticks=%d events=%d deaths=%d births_jobs=%d dropped=%d"
			% [
				count,
				peak,
				runner.world.units.size(),
				runner.world.cpp_ticks,
				events,
				deaths,
				births,
				runner.live.dropped
			]
		)
	)
	if _mode == "audit":
		print("visible ground probes by kind NONE/SQUAD/ENGINE/SECTION: %s" % str(_ground_kinds))
	print(
		(
			"hover meta rebuilt=%d reused=%d fallback=%d audited=%d measured=%d"
			% [hover.rebuilt, hover.reused, _fallbacks, _audited, _samples]
		)
	)
	_report("simulation_per_tick_us", stats[0])
	_report("handover_per_job_us", stats[1])
	if _mode == "audit":
		_report("old_query_us", _old_usec)
		_report("packed_query_us", _packed_usec)
		_report("packed_prepare_us", _audit_prepare)
	else:
		_report("hover_prepare_us", _prepare_usec)
		_report("hover_query_us", _query_usec)
		_report("hover_total_us", _total_usec)
	var complete := runner.live.dropped == 0 and peak >= count and _samples == 55
	return complete and (_mode != "audit" or _fallback_check(runner, hover, gap_view))


func _reset_samples() -> Array[PackedInt64Array]:
	_samples = 0
	_fallbacks = 0
	_audited = 0
	_ground_kinds = PackedInt32Array([0, 0, 0, 0])
	_prepare_usec.clear()
	_query_usec.clear()
	_total_usec.clear()
	_old_usec.clear()
	_packed_usec.clear()
	_audit_prepare.clear()
	return [PackedInt64Array(), PackedInt64Array()] as Array[PackedInt64Array]


func _measure_job(stats: Array[PackedInt64Array], runner: SimRunner) -> void:
	var tick_sum := 0
	var tick_rows := stats[0]
	var handovers := stats[1]
	for usec in runner.last_ticks_usec:
		tick_rows.append(usec)
		tick_sum += usec
	handovers.append(runner.last_job_usec - tick_sum)
	stats[0] = tick_rows
	stats[1] = handovers
	_samples += 1


## Deterministic pointer locations, including genuine actor body hits and empty sky.
func _probe(world: SimWorld, job: int) -> Vector2:
	if world.units.is_empty() or job % 3 == 0:
		return Vector2(-9999.0, -9999.0)
	var unit := world.units[(job * 117 + 47) % world.units.size()]
	var alpha := float(job % 5) * 0.25
	var foot := BattleSpace.unit_position(unit, alpha)
	var box := BattleSpace.body_rect(unit, foot)
	return box.get_center()


func _hover_job(
	world: SimWorld,
	display: SiegeDisplay,
	hover: PackedHover,
	point: Vector2,
	alpha: float,
	team: int,
	measured: bool
) -> bool:
	if _mode == "old":
		var before := Time.get_ticks_usec()
		HoverHint.pick(world, point, alpha, team)
		var total := Time.get_ticks_usec() - before
		if measured:
			_prepare_usec.append(0)
			_query_usec.append(total)
			_total_usec.append(total)
		return true
	var start := Time.get_ticks_usec()
	var ready := hover.prepare(world, display.latest())
	var prep := Time.get_ticks_usec() - start
	if not ready:
		_fallbacks += 1
		printerr("packed read unusable at %d" % world.tick)
		return false
	if _mode == "packed":
		var began := Time.get_ticks_usec()
		HoverHint.pick_packed(world, point, alpha, team, hover)
		var query := Time.get_ticks_usec() - began
		if measured:
			_prepare_usec.append(prep)
			_query_usec.append(query)
			_total_usec.append(prep + query)
		return true
	return _paired_query(world, hover, point, alpha, team, measured, prep)


func _paired_query(
	world: SimWorld,
	hover: PackedHover,
	point: Vector2,
	alpha: float,
	team: int,
	measured: bool,
	prep: int
) -> bool:
	var old: Array[int]
	var packed: Array[int]
	var a := 0
	var b := 0
	if (world.tick / _batch) % 2 == 0:
		var start := Time.get_ticks_usec()
		old = HoverHint.pick(world, point, alpha, team)
		a = Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		packed = HoverHint.pick_packed(world, point, alpha, team, hover)
		b = Time.get_ticks_usec() - start
	else:
		var start := Time.get_ticks_usec()
		packed = HoverHint.pick_packed(world, point, alpha, team, hover)
		b = Time.get_ticks_usec() - start
		start = Time.get_ticks_usec()
		old = HoverHint.pick(world, point, alpha, team)
		a = Time.get_ticks_usec() - start
	if old != packed:
		printerr("hover pick differs: tick %d, %s != %s" % [world.tick, old, packed])
		return false
	if measured:
		_old_usec.append(a)
		_packed_usec.append(b)
		_audit_prepare.append(prep)
	_audited += 1
	return true


func _verify_queries(world: SimWorld, hover: PackedHover, prior: int, team: int) -> bool:
	if world.units.is_empty():
		return true
	var alpha := float((prior / _batch) % 5) * 0.25
	for k in 6:
		var unit := world.units[(prior * 17 + k * 583) % world.units.size()]
		var rect := BattleSpace.body_rect(unit, BattleSpace.unit_position(unit, alpha))
		var point := rect.get_center()
		if k == 1:
			point.x = rect.position.x
		elif k == 2:
			point.x = rect.end.x
		elif k == 3:
			point.y = rect.position.y
		elif k == 4:
			point.y = rect.end.y
		elif k == 5:
			point = rect.end + Vector2(0.01, 0.01)
		for side: int in [team, 1 - team]:
			var old := Selection.units_at(world.units, point, BattleSpace.PROJECTION, alpha, side)
			var ids := PackedInt32Array([-1, -1])
			for i in 2:
				if old[i] != null:
					ids[i] = old[i].id
			var actual := hover.units_at(point, alpha, side)
			if ids != actual:
				printerr(
					(
						"actor pick differs at tick %d, point %s, alpha %s, team %d: %s != %s"
						% [world.tick, point, alpha, side, ids, actual]
					)
				)
				return false
			_audited += 1
	if world.siege != null:
		var wall := world.siege.fortress
		var points: Array[Vector2] = [Vector2(-9999, -9999)]
		for section in wall.segments:
			points.append(BattleSpace.project(wall.center(section), wall.height))
			if points.size() == 3:
				break
		for machine in world.siege.machines:
			if machine.active():
				points.append(BattleSpace.project(machine.pos) - Vector2(0, 10))
				break
		for ground in points:
			var expected := HoverHint.pick(world, ground, alpha, team)
			var actual := HoverHint.pick_packed(world, ground, alpha, team, hover)
			if expected != actual:
				printerr(
					"visible ground pick differs at %d: %s != %s" % [world.tick, expected, actual]
				)
				return false
			_ground_kinds[expected[0]] += 1
			_audited += 1
	return true


## Real accepted frames with skipped publications, not synthetic serial numbers.
func _gap_check(
	world: SimWorld, frame: SiegeDisplayFrame, view: PackedHover, prior: int, team: int
) -> bool:
	var before := view.rebuilt
	if not view.prepare(world, frame) or view.rebuilt != before + 1:
		printerr("gap did not establish full metadata at %d" % world.tick)
		return false
	return _verify_queries(world, view, prior, team)


func _fallback_check(runner: SimRunner, hover: PackedHover, gaps: PackedHover) -> bool:
	var frame := runner.live.display.latest()
	var read := PackedBattleRead.capture(runner.world, frame)
	if read == null:
		return false
	var hash_before := hash(read.actors())
	var mutation := read.actors()
	mutation[0] = -100
	if hash(read.actors()) != hash_before:
		return false
	var world := runner.world
	runner.hand_over()
	var accepted := hover.prepare(world, frame)
	var gap_accepted := gaps.prepare(world, frame)
	var stale_current := read.current(world, frame)
	print(
		(
			"reserve check tick=%d accepted=%s gap_accepted=%s stale_current=%s gap_rebuilds=%d"
			% [world.tick, accepted, gap_accepted, stale_current, gaps.rebuilt]
		)
	)
	return not accepted and not gap_accepted and not stale_current
