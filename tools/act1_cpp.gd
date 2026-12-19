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

const Play = preload("res://tools/act1_play.gd")


func _initialize() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	if not db.is_valid():
		quit(1)
		return
	var player := Play.new(db)
	var act := 1
	var only := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scenes="):
			only = arg.trim_prefix("--scenes=").split(",", false)
		elif arg.begins_with("--max-days="):
			player.max_days = maxi(0, arg.trim_prefix("--max-days=").to_int())
		elif arg == "--no-prep":
			player.prep = false
		elif arg.begins_with("--act="):
			act = maxi(1, arg.trim_prefix("--act=").to_int())
	if not NativeBridge.available():
		print("The native library is not loaded: nothing runs on C++ here.")
	var done := 0
	var total := 0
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
				% [id, scene.kind, scene.days, scene.battles, scene.result, scene.next]
			)
		)
	print("Act %d on C++: %d/%d scenes" % [act, done, total])
	quit(0)
