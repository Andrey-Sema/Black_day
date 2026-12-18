extends SceneTree

const Flight = preload("res://src/core/f9_flight.gd")


func _initialize() -> void:
	var trace := Flight.new()
	var trigger := 150_000_000
	var times: Array[int] = [
		trigger - 120_000_001,
		trigger - 120_000_000,
		trigger - 1,
		trigger,
		trigger + 1,
		trigger + 15_000_000,
		trigger + 15_000_001
	]
	for index in times.size():
		var row := PackedInt64Array()
		row.resize(Flight.WIDTH)
		row[0] = times[index]
		row[1] = 20_000 + index * 10_000
		row[2] = 1 if index < 4 else 2
		row[14] = -1
		row[17] = -1
		trace.frame(row)
		trace.event(times[index], row[2], index, "click", {})
	assert(trace.arm(trigger, 9000.5))
	assert(not trace.arm(trigger + 1, 9001.5))
	assert(not trace.due(trigger + 14_999_999))
	var report := trace.finish(trigger + 15_000_010)
	assert(report.post_complete and report.actual_after_us == Flight.AFTER)
	assert(report.frame_count == 5 and report.event_count == 5)
	assert(report.first_frame_end_relative_us == -Flight.BEFORE)
	assert(report.gpu_timing_frames == 0 and report.render_signal_frames == 0)
	assert(report.worst_frames[0][1] == 70_000)
	var data := Marshalls.base64_to_raw(str(report.payload))
	var json := data.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var payload: Dictionary = JSON.parse_string(json)
	assert(payload.frames[4][0] == Flight.AFTER and payload.frames[4][2] == 2)
	assert(payload.events[0][0] == -Flight.BEFORE and payload.events[4][1] == 2)
	assert(trace.arm(trigger + Flight.AFTER, 9015.5))
	assert(not trace.finish(trigger + Flight.AFTER + 1).post_complete)
	assert(trace.finish(trigger + Flight.AFTER + 1).is_empty())
	print("F9 window, overlap, generation, missing GPU, partial and encoder OK")
	quit()
