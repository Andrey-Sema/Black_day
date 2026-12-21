class_name F9Window
extends RefCounted
## Aggregate raw intervals for the fixed-length F9 comparison window.


static func summarize(
	buckets: Array[Dictionary], timings: Array[PackedInt64Array], generation: int
) -> Dictionary:
	var first := buckets.front() as Dictionary
	var lead := first.row as Dictionary
	var last := (buckets.back() as Dictionary).row as Dictionary
	if generation != DataConvert.to_int(lead.world_generation_end):
		return {"reason": "mixed_battle"}
	var camera: Vector2 = first.ab_camera
	var view_size: Vector2 = first.ab_view
	if not camera.is_finite() or not view_size.is_finite():
		return {"reason": "camera_not_measured"}
	var track := {
		"mode": lead.mode,
		"day": lead.day,
		"speed": lead.speed,
		"tick_start": lead.tick_start,
		"tick_end": last.tick_end,
		"camera": [camera.x, camera.y, view_size.x, view_size.y, first.ab_zoom],
	}
	var clocks := PackedInt64Array()
	var render := FrameHistory.RenderTimes.new()
	var totals := FrameHistory.Interval.new()
	var elapsed := 0
	var min_units := 2147483647
	var max_units := 0
	for i in buckets.size():
		var bucket: Dictionary = buckets[i]
		var row := bucket.row as Dictionary
		var problem := _check(bucket, row, lead, first, timings[i].size())
		if not problem.is_empty():
			return {"reason": problem}
		clocks.append_array(timings[i])
		render.merge(bucket.root as FrameHistory.RenderTimes)
		elapsed += DataConvert.to_int(bucket.elapsed)
		var units := DataConvert.to_int(row.units)
		min_units = mini(min_units, units)
		max_units = maxi(max_units, units)
		totals.ticks += DataConvert.to_int(row.ticks)
		totals.sim_usec += DataConvert.to_int(bucket.sim_usec)
		totals.jobs += DataConvert.to_int(bucket.jobs)
		totals.handover_usec += DataConvert.to_int(bucket.handover_usec)
		totals.held += DataConvert.to_int(row.held_frames)
		totals.draw_calls += DataConvert.to_int(bucket.ab_draw_calls)
		totals.ab_draw_known = totals.ab_draw_known and (bucket.ab_draw_known == true)
	track["units_min_max"] = [min_units, max_units]
	var out := {
		"window": track,
		"frames": clocks.size(),
		"ticks": totals.ticks,
		"jobs": totals.jobs,
		"render_cpu_samples": render.cpu_count,
		"render_gpu_samples": render.gpu_count,
		"seconds": elapsed / 1000000.0,
	}
	if clocks.size() < 300 or elapsed > 11_000_000 or totals.ticks == 0:
		out["reason"] = "insufficient_frames_or_ticks"
		return out
	FrameHistory._percentiles(out, "frame", clocks, clocks.size())  # sorts this copy
	var tail_n := ceili(clocks.size() / 100.0)
	var tail_us := 0
	for i in range(clocks.size() - tail_n, clocks.size()):
		tail_us += clocks[i]
	out["slowest_one_percent_frames"] = tail_n
	out["fps"] = clocks.size() * 1000000.0 / elapsed
	out["one_percent_low_fps"] = tail_n * 1000000.0 / tail_us
	out["sim_tick_ms"] = totals.sim_usec / (1000.0 * totals.ticks)
	out["held_frame_pct"] = totals.held * 100.0 / clocks.size()
	if totals.jobs > 0:
		out["handover_ms"] = totals.handover_usec / (1000.0 * totals.jobs)
	if totals.ab_draw_known and totals.draw_calls > 0:
		out["draw_calls"] = float(totals.draw_calls) / clocks.size()
	render.write(out, "render_")
	return out


static func _check(
	bucket: Dictionary, row: Dictionary, lead: Dictionary, first: Dictionary, count: int
) -> String:
	if (
		row.mixed == true
		or row.mode != lead.mode
		or row.day != lead.day
		or row.speed != lead.speed
		or row.world_generation_end != lead.world_generation_end
		or str(row.mode) not in ["attack", "defense", "field"]
	):
		return "mixed_battle"
	if (
		bucket.ab_view_changed == true
		or bucket.ab_camera != first.ab_camera
		or bucket.ab_view != first.ab_view
		or bucket.ab_zoom != first.ab_zoom
	):
		return "camera_moved"
	if count != DataConvert.to_int(row.frames):
		return "timings_truncated"
	return ""
