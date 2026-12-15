extends SceneTree
## Writes a fresh story profile standing at the first morning of a mission: the reproducible save
## of the benchmark (docs/performance/WINDOWS_BENCH.md), with no player's profiles read.
## godot --headless --path . -s res://tools/bench/make_save.gd -- --mission=raven_keep \
##     --out=tools/bench/saves/raven_keep_day1.json


func _initialize() -> void:
	var mission := ""
	var after := ""
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mission="):
			mission = arg.trim_prefix("--mission=")
		elif arg.begins_with("--after="):
			after = arg.trim_prefix("--after=")
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if mission.is_empty():
		mission = db.story.start
	var profile := StoryProfile.new()
	profile.name = "bench"
	if not after.is_empty():
		if not db.story.nodes.has(after):
			push_error("unknown predecessor %s" % after)
			quit(2)
			return
		profile.completed.append(after)
	if out.is_empty() or profile.prepare(db, mission) == null:
		push_error("usage: --mission=<an unlocked story id> [--after=<predecessor>] --out=<file>")
		quit(2)
		return
	var file := FileAccess.open(out, FileAccess.WRITE)
	if file == null:
		push_error("cannot write %s" % out)
		quit(2)
		return
	file.store_string(StoryCodec.encode(profile) + "\n")
	file.close()
	var state := profile.battle
	print("%s: %s, day %d of %d" % [out, state.story_id, state.day, state.duration])
	quit()
