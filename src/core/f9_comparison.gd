class_name F9Comparison
extends RefCounted
## Tags for an explicit, offline before/after comparison. No automatic baseline is selected.

const SCHEMA: int = 1


static func capture(
	replay: Replay, options: GameOptions, performance: Dictionary, pane: Dictionary
) -> Dictionary:
	var display: Dictionary = performance.get("display", {})
	var route: Dictionary = performance.get("simulation", {})
	var window: Dictionary = pane.get("window", {})
	var start := DataConvert.to_int(window.get("tick_start", -1))
	var end := DataConvert.to_int(window.get("tick_end", -1))
	var result := {
		"schema": SCHEMA,
		"version": BugReport.build_version(),
		"revision": _revision(),
		"engine": str(Engine.get_version_info().get("hash", "")),
		"build_kind": "debug" if OS.is_debug_build() else "release",
		"display": _display(display, options),
		"simulation": _simulation(route, start, end),
		"battle": str(replay.setup_id),
		"seed": replay.rng_seed,
		"setup_hash": JSON.stringify(replay.setup).sha256_text(),
		"orders_hash": _orders_hash(replay, end),
		"measurement": pane,
	}
	return result


static func _revision() -> String:
	# Build builders can stamp the Git revision, or the launcher can pass it after Godot's --.
	var tag := str(ProjectSettings.get_setting("application/config/build_revision", ""))
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--f9-build="):
			tag = arg.trim_prefix("--f9-build=")
	var hex := RegEx.new()
	hex.compile("^[0-9a-fA-F]{7,40}$")
	return tag.to_lower() if hex.search(tag) != null else "unstamped"


static func _display(display: Dictionary, options: GameOptions) -> Dictionary:
	var out := {
		"kind": DisplayServer.get_name(),
		"platform": OS.get_name(),
		"device_hash":
		(
			JSON
			. stringify([OS.get_name(), OS.get_processor_name(), display.get("gpu", "")])
			. sha256_text()
		),
		"ground_detail": options.ground_detail(),
		"ui_hash": JSON.stringify(options.snapshot()).sha256_text(),
	}
	if not display.is_empty():
		(
			out
			. merge(
				{
					"width": display.get("width"),
					"height": display.get("height"),
					"refresh_hz": display.get("refresh_hz"),
					"vsync_mode": display.get("vsync_mode"),
					"frame_ceiling": display.get("frame_ceiling"),
					"renderer": display.get("renderer"),
					"driver": RenderingServer.get_current_rendering_driver_name(),
					"window_mode": DisplayServer.window_get_mode(),
					"render_thread_setting":
					ProjectSettings.get_setting("rendering/driver/threads/thread_model", 1),
				}
			)
		)
	# Keep only the relevant engine switch, never the complete command line.
	var args := OS.get_cmdline_args()
	var index := args.find("--render-thread")
	if index >= 0 and index + 1 < args.size() and args[index + 1] in ["safe", "separate", "unsafe"]:
		out["render_thread_override"] = args[index + 1]
	return out


static func _simulation(route: Dictionary, start: int, end: int) -> String:
	# Old counters cover the whole battle. They prove this subwindow only if all ticks
	# followed C++ or none did, and the sampled tick range encloses both ends.
	if (
		start < 0
		or end <= start
		or route.is_empty()
		or DataConvert.to_int(route.get("from_tick", -1)) > start
		or DataConvert.to_int(route.get("to_tick", -1)) < end
	):
		return "unverified"
	var cpp := DataConvert.to_int(route.get("cpp_ticks", 0))
	if cpp == 0 and route.get("cpp_core_status") not in ["unconfirmed", "stopped"]:
		return str(route.get("mode", "unverified"))
	if cpp > 0 and cpp == DataConvert.to_int(route.get("ticks_observed", 0)):
		return SimRoute.CPP if route.get("mode") == SimRoute.CPP else "unverified"
	return "unverified"


static func _orders_hash(replay: Replay, through_tick: int) -> String:
	var orders: Array[Dictionary] = []
	for cmd in replay.commands:
		var accepted := cmd.queued_at if cmd.queued_at >= 0 else cmd.tick
		if accepted > through_tick:
			continue
		orders.append({"accepted": accepted, "seq": cmd.queued_order, "command": cmd.to_dict()})
	return JSON.stringify(orders).sha256_text()


static func write_summary(path: String, comparison: Dictionary) -> void:
	var pane: Dictionary = comparison.get("measurement", {})
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return
	file.store_line("Black Day F9 | Performance")
	file.store_line(TranslationServer.translate("No comparable baseline. One measurement only."))
	file.store_line(
		"Build %s (%s), %s" % [comparison.version, comparison.revision, comparison.simulation]
	)
	if pane.has("reason"):
		file.store_line("Sample unavailable: %s" % str(pane.reason))
		return
	file.store_line("%.2f s | %d frames | %d ticks" % [pane.seconds, pane.frames, pane.ticks])
	(
		file
		. store_line(
			(
				"FPS %.1f | 1%% low %.1f (slowest %d frames) | p95 %.2f ms | p99 %.2f ms"
				% [
					pane.fps,
					pane.one_percent_low_fps,
					pane.slowest_one_percent_frames,
					pane.frame_p95_ms,
					pane.frame_p99_ms,
				]
			)
		)
	)
	(
		file
		. store_line(
			(
				"Simulation %.3f ms/tick | render CPU/GPU %s/%s ms | draw calls %s"
				% [
					pane.sim_tick_ms,
					pane.get("render_cpu_ms", "n/a"),
					pane.get("render_gpu_ms", "n/a"),
					pane.get("draw_calls", "n/a"),
				]
			)
		)
	)
	file.store_line("Compare explicitly: python tools/compare_f9.py baseline.json candidate.json")
