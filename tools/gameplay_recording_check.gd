extends SceneTree
## Verify an opt-in gameplay recording on the same game/native build (without loading a profile).


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var path := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--file="):
			path = arg.trim_prefix("--file=")
	var data := GameplayRecording.read_signed(FileAccess.get_file_as_string(path))
	if data.is_empty():
		_fail("Missing, unsupported or invalid signed gameplay recording.")
		return
	if (
		str(data.get("owner")) != "c++"
		or DataConvert.to_bool(data.get("native_failed"))
		or DataConvert.to_bool(data.get("truncated"))
		or str(data.get("checksum", "")).is_empty()
		or not data.get("replay") is Dictionary
	):
		_fail("No complete native replay prefix in this recording.")
		return
	if (
		str(data.get("commit")) != BuildIdentity.commit()
		or (
			str(data.get("build"))
			!= str(ProjectSettings.get_setting("application/config/version", "dev"))
		)
		or DataConvert.to_int(data.get("owner_abi")) != SiegeSession.VERSION
	):
		_fail("Use the same build and native owner ABI as the recording.")
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(str(data.get("start_battle", "")), db, true)
	var replay := Replay.from_dict(data.get("replay") as Dictionary)
	var tick := DataConvert.to_int(data.get("tick"), -1)
	if state == null or replay == null or tick < 1:
		_fail("Invalid recording contents.")
		return
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	if (
		not runner.begin_defense(state, 1)
		or not runner.live.restore(world, tick, replay.commands, str(data["checksum"]))
		or world.get_winner() != DataConvert.to_int(data.get("winner"))
		or not world.validate().is_empty()
	):
		_fail("Native owner refused the recording or terminal state/checksum differs.")
		return
	print(
		(
			"Verified C++ replay: %s day %d | %d ticks | winner %d | %s"
			% [
				state.story_id,
				state.day,
				world.cpp_ticks,
				world.get_winner(),
				data["checksum"],
			]
		)
	)
	quit()


func _fail(reason: String) -> void:
	printerr(reason)
	quit(1)
