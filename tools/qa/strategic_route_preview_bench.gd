extends SceneTree
## Headless synthetic routing sample, not a real campaign/phone/rendering measurement.
## godot --headless --path . -s res://tools/qa/strategic_route_preview_bench.gd

const NODES := 615
const WARMUP := 5
const SAMPLES := 30


func _initialize() -> void:
	var nodes := PackedStringArray()
	var roads: Array = []
	var allowed: Array = []
	for i in NODES:
		nodes.append("qa_%03d" % i)
	for i in NODES - 1:
		roads.append({"a": nodes[i], "b": nodes[i + 1], "minutes": 2})
		allowed.append([nodes[i], nodes[i + 1]])
		if i + 10 < NODES:
			roads.append({"a": nodes[i], "b": nodes[i + 10], "minutes": 20})
			allowed.append([nodes[i], nodes[i + 10]])
	var map := StrategicRoadMap.read({"nodes": Array(nodes), "roads": roads})
	var static_before := OS.get_static_memory_usage()
	var global_peak_before := Performance.get_monitor(Performance.MEMORY_STATIC_MAX)
	var samples := PackedInt64Array()
	for index in WARMUP + SAMPLES:
		var at := Time.get_ticks_usec()
		var result := StrategicRoutePreview.find(map, nodes[0], nodes[-1], nodes, allowed, 0, 1228)
		var elapsed := Time.get_ticks_usec() - at
		if result.get("route") != nodes or DataConvert.to_int(result.get("minutes")) != 1228:
			printerr("Unexpected route in the fixture")
			quit(1)
			return
		if index >= WARMUP:
			samples.append(elapsed)
	samples.sort()
	print(
		(
			JSON
			. stringify(
				{
					"nodes": NODES,
					"roads": roads.size(),
					"warmup": WARMUP,
					"samples": SAMPLES,
					"min_us": samples[0],
					"p50_us": samples[SAMPLES / 2 - 1],
					"p95_us": samples[ceili(SAMPLES * 0.95) - 1],
					"max_us": samples[-1],
					"process_static_before_bytes": static_before,
					"process_static_after_bytes": OS.get_static_memory_usage(),
					"process_static_global_peak_before_bytes": global_peak_before,
					"process_static_global_peak_after_bytes":
					Performance.get_monitor(Performance.MEMORY_STATIC_MAX),
				}
			)
		)
	)
	quit()
