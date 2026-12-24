extends TestCase

const FIXTURE := "res://tests/sim/fixtures/raven_keep_d3_morning.json"
const FLAG := "--record-gameplay=raven_keep:3"


func test_capture_scope_is_explicit() -> void:
	assert_true(GameplayRecording.from_arguments([]) == null)
	assert_true(GameplayRecording.from_arguments(["--record-gameplay=../raven:-3"]) == null)
	assert_true(GameplayRecording.from_arguments([FLAG, FLAG]) == null)
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), db)
	assert_true(state != null)
	if state == null:
		return
	assert_false(GameplayRecording.from_arguments(["--record-gameplay=raven_keep:2"]).arm(state))
	assert_false(GameplayRecording.from_arguments(["--record-gameplay=salt_road:3"]).arm(state))
	assert_true(GameplayRecording.from_arguments([FLAG]).arm(state))


func test_raven_day_three_capture_replays_a_native_outcome() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var flow := CampaignFlow.new()
	flow.db = GameDB.load_default(SimWorld.TICK_RATE)
	flow.state = CampaignCodec.decode(FileAccess.get_file_as_string(FIXTURE), flow.db)
	assert_true(flow.state != null)
	if flow.state == null:
		return
	flow.gameplay_recording = GameplayRecording.from_arguments([FLAG])
	assert_true(flow.gameplay_recording.arm(flow.state))
	var world := BattleSetup.from_replay(flow.db, CampaignBattle.scenario(flow.state, flow.db))
	var before := flow.state.gold
	flow.receive("hire", "archer")
	flow.receive("hire", "not_a_real_unit")
	assert_true(flow.process(world, null))
	assert_true(flow.state.gold < before, "the first actual hire was paid")
	flow.receive("advance", "")
	assert_true(flow.process(world, null))
	var replay := CampaignBattle.scenario(flow.state, flow.db)
	world = BattleSetup.from_replay(flow.db, replay)
	var runner := SimRunner.new(world, false)
	assert_true(runner.begin_defense(flow.state, 71), "native ABI must admit the real fixture")
	if runner.live == null:
		return
	var candidate: SimSquad = world.squads[0]
	var destination := candidate.anchor + Vector2.LEFT * 64.0
	var command := MoveCommand.create(1, PackedInt32Array([candidate.id]), destination)
	var rejected := MoveCommand.create(1, PackedInt32Array([-1]), destination)
	assert_true(runner.queue_command(command))
	assert_eq(runner.refusal, "")
	assert_false(runner.queue_command(rejected))
	assert_eq(runner.refusal, rejected.validate(world), "the broken rule itself")
	assert_false(runner.refusal.is_empty())
	var why := runner.refusal
	replay.record(command)
	flow.gameplay_recording.order(flow.state, command, "queued")
	flow.gameplay_recording.order(flow.state, rejected, "rejected", why)
	runner.start(12)
	runner.collect()
	assert_eq(world.cpp_ticks, 12)
	assert_empty(world.validate())
	while world.tick < world.siege.assault_end and world.get_winner() == SimWorld.NO_WINNER:
		runner.start(mini(world.siege.assault_end - world.tick, 24))
		runner.collect()
		if world.cpp_failed:
			break
	var reached := world.tick
	assert_false(world.cpp_failed)
	assert_true(world.get_winner() in [0, 1])
	assert_empty(world.validate())
	var path := flow.gameplay_recording.finish(flow.state, world, replay, "terminal")
	assert_false(path.is_empty())
	if path.is_empty():
		return
	var raw := FileAccess.get_file_as_string(path)
	DirAccess.remove_absolute(path)
	assert_false(raw.contains("install_id"))
	assert_false(raw.contains("log_file"))
	var recording := GameplayRecording.read_signed(raw)
	assert_false(recording.is_empty())
	assert_true(
		GameplayRecording.read_signed(raw.replace("raven_keep", "changed_scene")).is_empty()
	)
	assert_eq(recording.get("owner"), "c++")
	assert_eq(DataConvert.to_int(recording.get("native_ticks")), reached)
	var preparation: Array = recording.get("preparation", [])
	assert_eq(preparation.size(), 3)
	var paid: Dictionary = preparation[0]
	var unpaid: Dictionary = preparation[1]
	assert_true(DataConvert.to_int(paid.get("gold_delta")) < 0)
	assert_eq((paid.get("ledger") as Array).size(), 1)
	assert_eq(DataConvert.to_int(unpaid.get("gold_delta")), 0)
	assert_eq((unpaid.get("ledger") as Array).size(), 0)
	var orders: Array = recording.get("orders", [])
	assert_eq((orders[0] as Dictionary).get("status"), "queued")
	assert_false((orders[0] as Dictionary).has("reason"))
	assert_eq((orders[1] as Dictionary).get("status"), "rejected")
	assert_eq((orders[1] as Dictionary).get("reason"), why)
	var morning := CampaignCodec.decode(str(recording.get("start_morning", "")), flow.db)
	assert_true(morning != null and morning.gold == before)
	var opening := CampaignCodec.decode(str(recording.get("start_battle", "")), flow.db, true)
	assert_true(opening != null)
	if opening == null:
		return
	var recorded := Replay.from_dict(recording.get("replay", {}) as Dictionary)
	assert_eq(recorded.commands.size(), 1)
	var restored := BattleSetup.from_replay(flow.db, recorded)
	var verifier := SimRunner.new(restored, false)
	assert_true(verifier.begin_defense(opening, 72))
	if verifier.live != null:
		assert_true(
			verifier.live.restore(restored, reached, recorded.commands, str(recording.checksum))
		)


func test_raven_first_day_is_recorded_through_scene_requests() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var scene := (
		(load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene).instantiate()
		as BattleSession
	)
	var directory := GameplayRecording.FOLDER
	# A clean user directory has no recordings yet, and listing a missing folder logs an error.
	assert_eq(DirAccess.make_dir_recursive_absolute(directory), OK)
	var before := DirAccess.get_files_at(directory)
	var hud := scene._hud
	hud.menu.allow_quit = false
	scene.experimental_defense = true
	scene._campaign.gameplay_recording = (
		GameplayRecording
		. from_arguments(
			[
				"--record-gameplay=raven_keep:1",
			]
		)
	)
	tree.root.add_child(scene)
	await _scene_frames(scene, 3)
	hud.menu.choose(&"story")
	scene._story.request("profile", "capture_ui_test")
	await _scene_frames(scene, 2)
	scene._story.request("deploy", "raven_keep")
	await _scene_frames(scene, 6)
	assert_true(scene._campaign.gameplay_recording.tracks(scene._campaign.state))
	hud.campaign_panel.requested.emit("hire", "archer")
	await _scene_frames(scene, 3)
	hud.campaign_panel.requested.emit("advance", "")
	await _scene_frames(scene, 24)
	scene.runner.collect()
	assert_true(scene.world.cpp_ticks > 0)
	scene.ticker.paused = true
	var squad: SimSquad = scene.world.squads[0]
	(
		scene
		. call(
			"_submit",
			(
				MoveCommand
				. create(
					scene.world.tick + 1,
					PackedInt32Array([squad.id]),
					squad.anchor + Vector2.LEFT * 64.0,
				)
			)
		)
	)
	hud.menu.open(GameMenu.Mode.PAUSE)
	hud.menu.choose(&"main")
	var created := PackedStringArray()
	for file: String in DirAccess.get_files_at(directory):
		if file not in before:
			created.append(file)
	assert_eq(created.size(), 1)
	if not created.is_empty():
		var path := directory.path_join(created[0])
		var raw := FileAccess.get_file_as_string(path)
		DirAccess.remove_absolute(path)
		var frame := GameplayRecording.read_signed(raw)
		assert_eq(frame.get("finish"), "left_scene")
		assert_eq(DataConvert.to_int(frame.get("day")), 1)
		assert_true(DataConvert.to_int(frame.get("native_ticks")) > 0)
		assert_eq((frame.get("orders", []) as Array).size(), 1)
		assert_false(raw.contains("capture_ui_test"), "no profile wrapper in export")
	scene.queue_free()
	await tree.process_frame


func _scene_frames(scene: BattleSession, count: int) -> void:
	for index in count:
		await tree.process_frame
		scene.call("_on_frame_pre_draw")
