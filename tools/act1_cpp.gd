extends SceneTree
## Act 1 on the C++ owner (docs/ACT1_CPP.md): for each Act 1 scene, plays its days and night
## raids through the opt-in native owner (SimRunner.begin_defense / begin_assault) and prints
## a table of verdicts (tools/act1_play.gd says when a scene is "C++"). Defenses get the
## scripted garrison's morning and no orders in battle; assaults are played by
## tools/act1_assault_bot.gd through SimCommand, as the interface does.
## The "Next" column names the next scenes and whether their first battle is admitted on C++
## (an assault's is required; a defense's admission is reported, it is the defense's own row).
## Usage: godot --headless --path . -s res://tools/act1_cpp.gd -- [--scenes=raven_keep,salt_road]
##   [--max-days=N] (play at most N days of each scene) [--act=1]
##   [--no-prep] (no morning purchases: the authored start of every day as it is)
##   [--no-assist] (no replay of a lost day with the bot's reinforcement)
##   [--defense-day-one] (Act I prepared daylight defenses only; separate diagnostic table)
##   [--jobs=N] (scenes played side by side in N processes; default: one per core, at most 8;
##   1 plays them all in this process). Every scene starts from its own route of won scenes,
##   so the table is the same either way.

const Play = preload("res://tools/act1_play.gd")
const MAX_JOBS: int = 8
## A child process of --jobs: play the --scenes and print their rows only.
const ROWS_ONLY: String = "--rows-only"


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var player := Play.new(db)
	var act := 1
	var defense_day_one := false
	var only := PackedStringArray()
	var jobs := mini(OS.get_processor_count(), MAX_JOBS)
	var rows_only := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--max-days="):
			player.max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg == "--no-prep":
			player.prep = false
		elif arg == "--no-assist":
			player.assist = false
		elif arg == "--defense-day-one":
			defense_day_one = true
		elif arg.begins_with("--act="):
			act = maxi(1, arg.trim_prefix("--act=").to_int())
		elif arg.begins_with("--jobs="):
			jobs = maxi(1, arg.trim_prefix("--jobs=").to_int())
		elif arg == ROWS_ONLY:
			rows_only = true
	if not NativeBridge.available():
		print("The native library is not loaded: nothing runs on C++ here.")
	if defense_day_one:
		if act != 1 or not player.prep or player.max_days != 0:
			printerr(
				"--defense-day-one already selects the prepared first daylight battle of Act I."
			)
			quit(2)
			return
		_prepared_defenses(player, only)
		quit(0)
		return
	if rows_only:
		for id in only:
			print(_row(id, player.play(id)))
		quit(0)
		return
	_play_act(player, act, only, jobs)
	quit(0)


func _play_act(player: Play, act: int, only: PackedStringArray, jobs: int) -> void:
	var db := player.db
	var ids := PackedStringArray()
	for id: String in db.story.order:
		if DataConvert.to_int(db.story.nodes[id].get("act", 1)) != act:
			continue
		if not only.is_empty() and id not in only:
			continue
		ids.append(id)
	var rows := {}
	if jobs > 1 and ids.size() > 1:
		rows = _rows_in_processes(ids, jobs)
	var done := 0
	print("| Scene | Kind | Days | Battles on C++ | Result | Next |")
	print("|---|---|---:|---:|---|---|")
	for id in ids:
		var row: String = rows.get(id, "")
		if row.is_empty():
			row = _row(id, player.play(id))
		if row.split(" | ")[4] == "C++":
			done += 1
		print(row)
	print("Act %d on C++: %d/%d scenes" % [act, done, ids.size()])


static func _row(id: String, scene: Play.Scene) -> String:
	return (
		"| %s | %s | %d | %d | %s | %s |"
		% [id, scene.kind, scene.days, scene.battles, scene.result, _next(scene)]
	)


## Plays [param ids] in up to [param jobs] child processes, one scene per process, each
## process taking the next scene in story order. Returns the table row of each scene by id
## (a scene whose process gave no row is played again here). Other output of the children
## (warnings, errors) is printed as it comes.
func _rows_in_processes(ids: PackedStringArray, jobs: int) -> Dictionary:
	var shared := {"next": 0, "rows": {}}
	var lock := Mutex.new()
	var passed := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--max-days=") or arg in ["--no-prep", "--no-assist"]:
			passed.append(arg)
	var threads: Array[Thread] = []
	for i in mini(jobs, ids.size()):
		var thread := Thread.new()
		thread.start(_child_loop.bind(ids, passed, shared, lock))
		threads.append(thread)
	for thread in threads:
		thread.wait_to_finish()
	return shared["rows"]


## Godot's and the game's start-up lines, which every child prints.
static func _is_banner(line: String) -> bool:
	return line.begins_with("Godot Engine v") or line.begins_with("[INFO] [app] ")


static func _child_loop(
	ids: PackedStringArray, passed: PackedStringArray, shared: Dictionary, lock: Mutex
) -> void:
	while true:
		lock.lock()
		var index: int = shared["next"]
		shared["next"] = index + 1
		lock.unlock()
		if index >= ids.size():
			return
		var id := ids[index]
		var args := PackedStringArray(
			["--headless", "--path", ProjectSettings.globalize_path("res://")]
		)
		args.append_array(["-s", "res://tools/act1_cpp.gd", "--", "--scenes=" + id, ROWS_ONLY])
		args.append_array(passed)
		var output: Array = []
		OS.execute(OS.get_executable_path(), args, output, true)
		var row := ""
		var other := PackedStringArray()
		for line: String in "".join(PackedStringArray(output)).split("\n", false):
			if line.begins_with("| %s |" % id):
				row = line
			elif not (line.strip_edges().is_empty() or _is_banner(line)):
				other.append(line)
		lock.lock()
		(shared["rows"] as Dictionary)[id] = row
		for line in other:
			print("[%s] %s" % [id, line])
		lock.unlock()


func _prepared_defenses(player: Play, only: PackedStringArray) -> void:
	print("| Scene | Admitted | Tick of refusal/outcome |")
	print("|---|---|---|")
	for id: String in player.db.story.order:
		if DataConvert.to_int(player.db.story.nodes[id].get("act", 1)) != 1:
			continue
		if player.db.story.is_assault(id) or (not only.is_empty() and id not in only):
			continue
		var report: Play.DayReport = player.prepared_defense_day(id)
		var tick := "not started" if report.tick < 0 else "t%d" % report.tick
		print(
			(
				"| %s | %s | %s: %s (native ticks: %d) |"
				% [
					id,
					"yes" if report.admitted else "no",
					tick,
					report.result.replace("|", "\\|"),
					report.native_ticks
				]
			)
		)


## The Next column; days won only after the bot's reinforcement come first.
static func _next(scene: Play.Scene) -> String:
	if scene.reinforced.is_empty():
		return scene.next
	var note := "reinforced %s" % ", ".join(scene.reinforced)
	return note if scene.next.is_empty() else "%s; %s" % [note, scene.next]
