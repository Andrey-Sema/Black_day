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
##   [--test-daily-gold] (explicit test funding once per eligible dawn)
##   [--tactical-assist] (one paid alternative if an ordinary reinforced daylight battle loses)
##   [--defense-day-one] (Act I prepared daylight defenses only; separate diagnostic table)

const Play = preload("res://tools/act1_play.gd")


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var player := Play.new(db)
	var act := 1
	var defense_day_one := false
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--max-days="):
			player.max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg == "--test-daily-gold":
			player.test_daily_gold = true
		elif arg == "--no-prep":
			player.prep = false
		elif arg == "--no-assist":
			player.assist = false
		elif arg == "--tactical-assist":
			player.tactical_assist = true
		elif arg == "--defense-day-one":
			defense_day_one = true
		elif arg.begins_with("--act="):
			act = maxi(1, arg.trim_prefix("--act=").to_int())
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
	_play_act(player, act, only)
	quit(0)


func _play_act(player: Play, act: int, only: PackedStringArray) -> void:
	var db := player.db
	var done := 0
	var total := 0
	if player.tactical_assist:
		print("Mode: tactical assist")
	print("| Scene | Kind | Days | Battles on C++ | Result | Next |")
	print("|---|---|---:|---:|---|---|")
	for id: String in db.story.order:
		if DataConvert.to_int(db.story.nodes[id].get("act", 1)) != act:
			continue
		if not only.is_empty() and id not in only:
			continue
		total += 1
		var scene: Play.Scene = player.play(id)
		if scene.result == "C++":
			done += 1
		print(
			(
				"| %s | %s | %d | %d | %s | %s |"
				% [id, scene.kind, scene.days, scene.battles, scene.result, _next(scene)]
			)
		)
	print("Act %d on C++: %d/%d scenes" % [act, done, total])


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
	if not scene.reinforced.is_empty():
		notes.append("reinforced %s" % ", ".join(scene.reinforced))
	if not scene.tactical.is_empty():
		notes.append("tactical %s" % ", ".join(scene.tactical))
	if not scene.next.is_empty():
		notes.append(scene.next)
	return "; ".join(notes)
