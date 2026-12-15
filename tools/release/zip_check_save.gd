extends SceneTree
## A story profile standing at the first morning of any mission, for tools/release/zip_check.ps1
## (like tools/bench/make_save.gd, which only reaches missions open from a fresh profile).
## Run it inside the checkout of the commit the ZIP was built from, so the save is in that
## build's own format:
##   godot --headless --path . -s res://tools/release/zip_check_save.gd -- \
##       --mission=ridge_pass --completed=start --out=/tmp/ridge_pass_day1.json
## --completed lists story ids marked done before the mission, in order; "start" is the
## story's first mission.


func _initialize() -> void:
	var mission := ""
	var out := ""
	var done: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mission="):
			mission = arg.trim_prefix("--mission=")
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg.begins_with("--completed="):
			done = arg.trim_prefix("--completed=").split(",", false)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.name = "zipcheck"
	for id in done:
		profile.completed.append(db.story.start if id == "start" else id)
	if mission.is_empty() or out.is_empty() or profile.prepare(db, mission) == null:
		printerr("cannot prepare %s after %s" % [mission, ",".join(profile.completed)])
		quit(2)
		return
	var file := FileAccess.open(out, FileAccess.WRITE)
	if file == null:
		printerr("cannot write %s" % out)
		quit(2)
		return
	file.store_string(StoryCodec.encode(profile) + "\n")
	file.close()
	var state := profile.battle
	print(
		(
			"%s: %s, day %d of %d, phase %d"
			% [out, state.story_id, state.day, state.duration, state.phase]
		)
	)
	quit()
