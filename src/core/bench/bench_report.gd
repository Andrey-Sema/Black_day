class_name BenchReport
extends RefCounted
## Files of one benchmark run (docs/performance/WINDOWS_BENCH.md), in --bench-out:
##   <label>-<run>.json           everything: status, build, machine, settings, segments
##   <label>-<run>-segments.csv   one row per segment (the columns below, same in every build)
##   <label>-<run>-frames.csv     every frame interval, for pooled percentiles across runs
##   <label>-<run>-ticks.csv      every SimWorld.step time

## Run columns first, then the segment summary (BenchSegment.summary) and its notes.
const COLUMNS: Array[String] = [
	"label",
	"run",
	"commit",
	"version",
	"debug_build",
	"scenario",
	"scenario_sha256",
	"save_sha256",
	"window",
	"renderer",
	"gpu",
	"cpu",
	"os",
	"segment",
	"kind",
	"speed",
	"seconds",
	"frames",
	"fps",
	"fps_1pct_low",
	"frame_p50_ms",
	"frame_p95_ms",
	"frame_p99_ms",
	"frame_max_ms",
	"frames_over_33ms",
	"frames_over_100ms",
	"held_frames",
	"ticks",
	"tps",
	"tick_mean_ms",
	"tick_p50_ms",
	"tick_p95_ms",
	"tick_p99_ms",
	"tick_max_ms",
	"dropped_ticks",
	"start_tick",
	"end_tick",
	"worlds",
	"checksum",
	"switch_ms",
	"phase_from",
	"phase_to",
	"ended_early",
	"sim_path",
	"sim_cpp_ticks",
	"sim_separation",
	"sim_soldiers",
	"sim_target_search",
	"sim_batch_stepped",
	"sim_batch_handed_back",
	"sim_search_calls",
	"sim_search_fallbacks",
]
## The run columns of COLUMNS, taken from the run's meta.
const RUN_COLUMNS: int = 13

var folder: String = ""
var label: String = "A"
var run: int = 1
var meta: Dictionary = {}
## FrameHistory trace rows of the battle window (FrameHistory.TraceColumn + DrawProbe slots).
var trace_rows: Array[PackedInt64Array] = []


func stem() -> String:
	return folder.path_join("%s-%d" % [label, run])


## Writes the run. Returns "" or what went wrong.
func write(status: String, reason: String, segments: Array[BenchSegment]) -> String:
	var error := DirAccess.make_dir_recursive_absolute(folder)
	if error != OK:
		return "cannot create %s (%s)" % [folder, error_string(error)]
	var rows: Array[Dictionary] = []
	for segment in segments:
		rows.append(segment.summary())
	var data := {
		"schema": 1,
		"status": status,
		"reason": reason,
		"meta": meta,
		"segments": rows,
	}
	var problem := _store(stem() + ".json", JSON.stringify(data, "  ") + "\n")
	if problem.is_empty():
		problem = _store(stem() + "-segments.csv", segments_csv(rows))
	if problem.is_empty():
		problem = _store(stem() + "-frames.csv", frames_csv(segments))
	if problem.is_empty():
		problem = _store(stem() + "-ticks.csv", ticks_csv(segments))
	if problem.is_empty() and not trace_rows.is_empty():
		problem = _store(stem() + "-trace.csv", trace_csv())
	return problem


func trace_csv() -> String:
	var lines := PackedStringArray([",".join(FrameHistory.trace_header())])
	for row in trace_rows:
		var cells := PackedStringArray()
		for value in row:
			cells.append(str(value))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


func segments_csv(rows: Array[Dictionary]) -> String:
	var lines := PackedStringArray([",".join(COLUMNS)])
	for row in rows:
		var cells := PackedStringArray()
		for i in COLUMNS.size():
			var column := COLUMNS[i]
			cells.append(cell(meta.get(column, "") if i < RUN_COLUMNS else row.get(column, "")))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


func frames_csv(segments: Array[BenchSegment]) -> String:
	var lines := PackedStringArray(["label,run,segment,kind,frame,frame_ms,held"])
	for segment in segments:
		var prefix := "%s,%d,%s,%s," % [cell(label), run, cell(segment.name), segment.kind]
		for i in segment.frames.size():
			lines.append(prefix + "%d,%.3f,%d" % [i, segment.frames[i] / 1000.0, segment.held[i]])
	return "\n".join(lines) + "\n"


func ticks_csv(segments: Array[BenchSegment]) -> String:
	var lines := PackedStringArray(["label,run,segment,kind,tick_ms"])
	for segment in segments:
		var prefix := "%s,%d,%s,%s," % [cell(label), run, cell(segment.name), segment.kind]
		for usec in segment.ticks:
			lines.append(prefix + "%.3f" % (usec / 1000.0))
	return "\n".join(lines) + "\n"


## A CSV cell: quoted when it holds a comma, a quote or a line break.
static func cell(value: Variant) -> String:
	var text := ""
	if value is bool:
		text = "1" if value else "0"
	elif value is float:
		text = String.num(DataConvert.to_float(value), 3)
	elif value != null:
		text = str(value)
	if text.contains(",") or text.contains('"') or text.contains("\n"):
		return '"%s"' % text.replace('"', '""')
	return text


static func _store(path: String, text: String) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "cannot write %s (%s)" % [path, error_string(FileAccess.get_open_error())]
	file.store_string(text)
	file.close()
	return ""
