extends SceneTree
## Win share of Act I scenes under small changes of the start (docs/ACT1_CPP.md): one won battle
## proves nothing. Each scene is played as tools/act1_cpp.gd plays it, with its opening gold moved
## by start K = 1..N: +25, -25, +50, -50, ... gold (the carry a player might bring from the
## scenes before; the seed stays authored), and the tool counts how many of the starts reach the
## scene's victory on C++ and on which day the others stop.
## Usage: godot --headless --path . -s res://tools/act1_spread.gd -- --scenes=white_mill
##   [--seeds=20] (starts 1..N; --base adds the unchanged start 0) [--jobs=4] [--no-prep]
##   [--no-assist] [--nudge] (move the battle, not the purse: start K scales every unit's speed by
##   +1, -1, +2, -2... hundredths of a percent. Nearby purses mostly buy the same morning and
##   replay the same battle, so without --nudge a high share may be one lucky trajectory.)
##   [--why] (print tools/act1_loss_probe.gd lines for each lost day)

const Play = preload("res://tools/act1_play.gd")
const Probe = preload("res://tools/act1_loss_probe.gd")
const ONE: String = "--one="
const NUDGE: String = "--nudge"
const NUDGE_STEP: float = 0.0001


## tools/act1_play.gd with a changed opening balance and an optional loss probe.
class Spread:
	extends "res://tools/act1_play.gd"

	var scene_id: String = ""
	## Gold added to (below zero, taken from) the scene's opening balance at its first dawn, as
	## a player who carried a little more or less from the scenes before. The authored seed
	## stays: the owner admits only the authored seed of a story day.
	var gold_offset: int = 0
	var probe: Probe
	var _moved: bool = false

	func fund_test_dawn(state: CampaignState) -> void:
		if not _moved and state.story_id == scene_id and state.day == 1 and gold_offset != 0:
			_moved = true
			state.open_balance("carry", maxi(0, state.gold + gold_offset))
		super(state)

	func _verify(state: CampaignState, source: Replay, world: SimWorld) -> String:
		if probe != null:
			probe.finish(state, world)
		return super(state, source, world)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var scenes := PackedStringArray()
	var seeds := 20
	var jobs := mini(OS.get_processor_count(), 8)
	var base := false
	var one := ""
	for arg in args:
		if arg.begins_with("--scenes="):
			scenes = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--seeds="):
			seeds = maxi(1, arg.trim_prefix("--seeds=").to_int())
		elif arg.begins_with("--jobs="):
			jobs = maxi(1, arg.trim_prefix("--jobs=").to_int())
		elif arg == "--base":
			base = true
		elif arg.begins_with(ONE):
			one = arg.trim_prefix(ONE)
	if not one.is_empty():
		_one(one, args)
		quit()
		return
	if scenes.is_empty():
		printerr("--scenes=a,b is required")
		quit(2)
		return
	var work: Array[String] = []
	for id in scenes:
		for offset in range(0 if base else 1, seeds + 1):
			work.append("%s:%d" % [id, offset])
	var rows := _parallel(work, jobs, args)
	_summary(scenes, rows)
	quit()


## Plays one scene at one seed offset in this process and prints its row (and probe lines).
func _one(spec: String, args: PackedStringArray) -> void:
	var parts := spec.split(":")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var nudged := NUDGE in args
	if nudged:
		nudge(db, step(parts[1].to_int()))
	var player := Spread.new(db)
	player.prep = "--no-prep" not in args
	player.assist = "--no-assist" not in args
	player.scene_id = parts[0]
	player.gold_offset = 0 if nudged else 25 * step(parts[1].to_int())
	if "--why" in args:
		player.probe = Probe.new()
	var probe := player.probe if player.probe != null else Probe.new()
	var scene := player.play(parts[0])
	for line in probe.lines:
		print("WHY\t%s\t%s" % [spec, line])
	print(
		(
			"ROW\t%s\t%s\t%d\t%s\t%s"
			% [parts[0], parts[1], scene.battles, scene.result, ",".join(scene.reinforced)]
		)
	)


## Start K's step from the authored start: 0, +1, -1, +2, -2, ...
static func step(k: int) -> int:
	return (1 if k % 2 == 1 else -1) * ((k + 1) / 2) if k > 0 else 0


## A change no player would notice that still sends every battle its own way.
static func nudge(db: GameDB, steps: int) -> void:
	for unit: UnitDef in db.units.values():
		unit.speed *= 1.0 + steps * NUDGE_STEP


func _parallel(work: Array[String], jobs: int, args: PackedStringArray) -> Array[String]:
	var passthrough := PackedStringArray()
	for arg in args:
		if arg in ["--no-prep", "--no-assist", "--why", NUDGE]:
			passthrough.append(arg)
	var shared := {"next": 0, "rows": [] as Array[String]}
	var lock := Mutex.new()
	var threads: Array[Thread] = []
	for _i in mini(jobs, work.size()):
		var thread := Thread.new()
		thread.start(_worker.bind(work, passthrough, shared, lock))
		threads.append(thread)
	for thread in threads:
		thread.wait_to_finish()
	var rows: Array[String] = []
	rows.assign(shared["rows"] as Array)
	return rows


func _worker(
	work: Array[String], passthrough: PackedStringArray, shared: Dictionary, lock: Mutex
) -> void:
	while true:
		lock.lock()
		var index: int = shared["next"]
		shared["next"] = index + 1
		lock.unlock()
		if index >= work.size():
			return
		var argv := PackedStringArray(
			["--headless", "--path", ProjectSettings.globalize_path("res://")]
		)
		argv.append_array(["-s", "res://tools/act1_spread.gd", "--", ONE + work[index]])
		argv.append_array(passthrough)
		var output: Array = []
		OS.execute(OS.get_executable_path(), argv, output, true)
		var found := false
		lock.lock()
		for line: String in "".join(PackedStringArray(output)).split("\n", false):
			if line.begins_with("WHY\t"):
				print(line)
			elif line.begins_with("ROW\t"):
				print(line)
				(shared["rows"] as Array[String]).append(line)
				found = true
		if not found:
			var cells := work[index].split(":")
			(shared["rows"] as Array[String]).append(
				"ROW\t%s\t%s\t0\tno row from the child\t" % [cells[0], cells[1]]
			)
		lock.unlock()


func _summary(scenes: PackedStringArray, rows: Array[String]) -> void:
	print("| Scene | Starts | Won | Stops |")
	print("|---|---:|---:|---|")
	for id in scenes:
		var total := 0
		var won := 0
		var stops: Dictionary[String, int] = {}
		for row in rows:
			var cells := row.split("\t")
			if cells.size() < 5 or cells[1] != id:
				continue
			total += 1
			if cells[4] == "C++":
				won += 1
				continue
			var stop := cells[4].get_slice(":", 0).strip_edges()
			if "lost" in cells[4]:
				stop += " lost"
			elif "refused" in cells[4]:
				stop += " refused"
			stops[stop] = stops.get(stop, 0) + 1
		var parts := PackedStringArray()
		var keys: Array[String] = []
		keys.assign(stops.keys())
		keys.sort()
		for key in keys:
			parts.append("%s ×%d" % [key, stops[key]])
		print("| %s | %d | %d | %s |" % [id, total, won, ", ".join(parts)])
