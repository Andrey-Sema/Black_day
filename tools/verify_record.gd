extends SceneTree
## Proves the local endless-siege record by replaying the run that set it.
## Usage: godot --headless -s res://tools/verify_record.gd -- [--file=user://records.json]


func _initialize() -> void:
	var path := RecordBook.PATH
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--file="):
			path = arg.trim_prefix("--file=")
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var book := RecordBook.load_local(path)
	if not db.is_valid() or book.endless_waves == 0:
		print("no signed endless record in %s" % path)
		quit(2)
		return
	var replay := Replay.from_dict(book.endless_replay)
	var reached := RecordAudit.endless_waves(db, replay, SimWorld.TICK_RATE * 3600)
	var proven := reached >= book.endless_waves
	print("claimed %d waves, replay reaches %d: %s" % [book.endless_waves, reached, proven])
	quit(0 if proven else 1)
