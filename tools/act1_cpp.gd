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
##   [--challenge=-1|0|1] (the story's level: easy, medium, hard; default medium)
##   [--enemy-gold=N] (the enemy's purse in percent of the authored one: with a small one the
##   garrison holds every day, so the run checks that the core takes them all)
##   [--days-shift=N] (N more scenes won before this one: another route of the story)
##   [--no-prep] (no morning purchases: the authored start of every day as it is)
##   [--player-tactics] (use the player-inspired tool defender; no extra gold)
##   [--no-assist] (no replay of a lost day with the bot's reinforcement)
##   [--test-daily-gold] (explicit test funding once per eligible dawn; requires --jobs=1)
##   [--test-retry-gold] (after a loss retry with +500 per loss, up to 10; --no-assist)
##   [--report-bot-prep] (print the ordinary bot gold, crystals and doctrine changes)
##   [--tactical-assist] (one paid alternative after a reinforced loss; requires --jobs=1)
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
	var flags := OS.get_cmdline_user_args()
	for arg in flags:
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--max-days="):
			player.max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg.begins_with("--challenge="):
			player.challenge = clampi(arg.trim_prefix("--challenge=").to_int(), -1, 1)
		elif arg.begins_with("--enemy-gold="):
			_thin_purse(db, clampi(arg.trim_prefix("--enemy-gold=").to_int(), 1, 100))
		elif arg.begins_with("--days-shift="):
			player.days_shift = arg.trim_prefix("--days-shift=").to_int()
		elif arg == "--test-daily-gold":
			player.test_daily_gold = true
		elif arg == "--test-retry-gold":
			player.test_retry_gold = true
		elif arg == "--report-bot-prep":
			player.report_bot_prep = true
		elif arg == "--no-prep":
			player.prep = false
		elif arg == "--no-assist":
			player.assist = false
		elif arg == "--player-tactics":
			player.player_tactics = true
		elif arg == "--tactical-assist":
			player.tactical_assist = true
		elif arg == "--defense-day-one":
			defense_day_one = true
		elif arg.begins_with("--act="):
			act = maxi(1, arg.trim_prefix("--act=").to_int())
		elif arg.begins_with("--jobs="):
			jobs = maxi(1, arg.trim_prefix("--jobs=").to_int())
		elif arg == ROWS_ONLY:
			rows_only = true
	var problem := _validate_experiments(player, flags, jobs, rows_only, defense_day_one)
	if not problem.is_empty():
		printerr(problem)
		quit(2)
		return
	if player.test_retry_gold:
		print("Mode: +500 per lost attempt, morning retry (unverified), max 10 per day")
	if player.test_daily_gold:
		print("Mode: funded test (+5000 per eligible dawn; treasury cap applies)")
	if player.tactical_assist and (defense_day_one or not player.prep or not player.assist):
		printerr("--tactical-assist needs the normal preparation and reinforcement.")
		quit(2)
		return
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


static func _thin_purse(db: GameDB, percent: int) -> void:
	var director := db.rules.director
	for level in director.challenge_budget_percent.size():
		director.challenge_budget_percent[level] = maxi(
			1, director.challenge_budget_percent[level] * percent / 100
		)
	db.rules.events.hard_enemy_gold = db.rules.events.hard_enemy_gold * percent / 100


static func _validate_experiments(
	player: Play, flags: PackedStringArray, jobs: int, rows_only: bool, defense_day_one: bool
) -> String:
	if player.player_tactics and player.tactical_assist:
		return "--player-tactics and --tactical-assist are separate experiments; select one."
	if (
		(
			player.test_daily_gold
			or player.tactical_assist
			or player.test_retry_gold
			or player.report_bot_prep
		)
		and (rows_only or jobs != 1 or "--jobs=1" not in flags)
	):
		return "Funded and diagnostic Act I runs require explicit --jobs=1 and no --rows-only."
	if (
		player.test_retry_gold
		and (
			player.assist
			or player.test_daily_gold
			or player.tactical_assist
			or not player.prep
			or defense_day_one
		)
	):
		return "--test-retry-gold needs --no-assist, normal prep and no other test grants."
	return ""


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
	if player.tactical_assist:
		print("Mode: tactical assist")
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
		if (
			arg.begins_with("--max-days=")
			or arg.begins_with("--challenge=")
			or arg.begins_with("--enemy-gold=")
			or arg.begins_with("--days-shift=")
			or arg in ["--no-prep", "--no-assist", "--player-tactics"]
		):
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
	var notes := PackedStringArray()
	if not scene.retries.is_empty():
		notes.append("test retry %s" % ", ".join(scene.retries))
	if not scene.reinforced.is_empty():
		notes.append("reinforced %s" % ", ".join(scene.reinforced))
	if not scene.tactical.is_empty():
		notes.append("tactical %s" % ", ".join(scene.tactical))
	if not scene.next.is_empty():
		notes.append(scene.next)
	return "; ".join(notes)
