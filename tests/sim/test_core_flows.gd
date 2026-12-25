extends TestCase
## The app-side controllers around the simulation: campaign and story flows, battle review,
## bug reports, the logger and the runner. user:// is a throwaway directory in test runs.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_campaign_flow_handles_every_request_and_a_full_day() -> void:
	var menu := CommanderMenu.new()
	var flow := CampaignFlow.new()
	flow.reset(db, 61, menu)
	var captain := _roster_id(flow.state, "captain")
	var requests := [
		["hire", "archer"],
		["dismiss", "99999"],
		["build", "barracks"],
		["hire", "archer"],
		["gear", "%d 1" % captain],
		["gear", "broken"],
		["banner", "1"],
		["stock", "powder"],
		["ransom", ""],
		["fortify", ""],
		["unknown", ""],
	]
	for request: Array in requests:
		flow.receive(str(request[0]), str(request[1]))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	flow.process(world, menu)
	assert_eq(flow.state.heraldry, 1)
	assert_true(flow.state.buildings.has("barracks"))
	flow.receive("dismiss", str(_roster_id(flow.state, "archer")))
	flow.process(world, menu)
	# This checkpoint test needs a defended keep, not a win with no preparation.
	StoryBot.prepare(db, flow.state)
	flow.receive("advance", "")
	assert_true(flow.process(world, menu), "the morning advance starts the battle")
	assert_eq(flow.state.phase, CampaignState.Phase.ASSAULT)
	var battle := StoryBot.fight(db, flow.state)
	assert_eq(battle.get_winner(), 0)
	assert_true(flow.process(battle, menu), "settling the won battle changes the campaign")
	flow.receive("ransom", "")
	flow.receive("advance", "")
	flow.process(battle, menu)
	assert_eq(flow.notice, "Day saved.")
	assert_eq(flow.state.day, 2)
	flow.receive("load", "")
	assert_true(flow.process(battle, menu))
	assert_eq(flow.notice, "Checkpoint loaded.")
	flow.receive("retry", "")
	flow.process(battle, menu)
	assert_eq(flow.notice, "Morning preparations restored.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CampaignFile.PATH))
	flow.receive("load", "")
	flow.process(battle, menu)
	assert_eq(flow.notice, "No readable checkpoint.")
	flow.retry = ""
	flow.receive("retry", "")
	flow.process(battle, menu)
	assert_eq(flow.notice, "No morning preparations to restore.")
	flow.state.roster.clear()
	flow.state.phase = CampaignState.Phase.MORNING
	flow.receive("advance", "")
	flow.process(battle, menu)
	assert_eq(flow.notice, "Hire a fit squad before starting the battle.")
	menu.night.free()
	menu.challenges.free()
	menu.free()


func test_story_flow_profiles_routes_upgrades_and_victory() -> void:
	var story := StoryFlow.new()
	# A private file: StoryFlow saves the chosen profile, and the real options are shared by
	# every test process (an easy challenge there made defense scenes lose their C++ pilot).
	const OPTIONS := "user://test-core-flows-options.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OPTIONS))
	story.options = GameOptions.load_local(OPTIONS)
	story.options.challenge = -1
	# Earlier tests that boot the game may have created the default profile already.
	var default_profile := ProjectSettings.globalize_path(StoryFlow.DIRECTORY % "default")
	if FileAccess.file_exists(default_profile):
		DirAccess.remove_absolute(default_profile)
	story.bind(db)
	assert_eq(story.notice, "Profile created.")
	var campaign := CampaignFlow.new()
	campaign.db = db
	campaign.state = CampaignState.start(db, 1, 1, 0)
	for request: Array in [
		["profile", "bad name!"],
		["profile", "flow"],
		["close", ""],
		["open", ""],
		["assault", ""],
		["research", "nothing"],
		["deploy", "nowhere"],
	]:
		story.request(str(request[0]), str(request[1]))
	story.process(campaign)
	assert_true(story.assault_requested)
	assert_eq(story.notice, "Choose an available route.")
	story.request("deploy", db.story.start)
	assert_true(story.process(campaign))
	assert_eq(campaign.state, story.profile.battle)
	assert_eq(campaign.state.challenge, -1, "the chosen challenge reaches the battle")
	story.request("deploy", db.story.start)
	assert_false(story.process(campaign), "deploying the running route only closes the map")
	story.request("research", "anything")
	story.process(campaign)
	assert_eq(story.notice, "Choose campaign upgrades between encounters.")
	var state := campaign.state
	state.phase = CampaignState.Phase.MORNING
	story.sync(state, true)
	assert_eq(story.notice, "Profile checkpoint saved.")
	state.phase = CampaignState.Phase.VICTORY
	state.day = state.duration
	story.sync(state, true)
	assert_eq(story.notice, "Stage completed and saved.")
	assert_true(story.profile.completed.has(db.story.start))
	var options := story.profile.research_options(db.story)
	if not options.is_empty():
		story.request("research", str((options[0] as Dictionary)["id"]))
		story.process(campaign)
		assert_eq(story.notice, "Profile updated.")
	story.request("relic", "missing")
	story.process(campaign)
	assert_eq(story.notice, "This option is unavailable.")
	story.request("profile", "flow")
	story.process(campaign)
	assert_eq(story.notice, "Profile loaded.")
	var path := StoryFlow.DIRECTORY % "flow"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{}")
	file.close()
	story.request("profile", "flow")
	story.process(campaign)
	assert_eq(story.notice, "Checkpoint is invalid.")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func test_battle_review_records_history_awards_and_endless_records() -> void:
	var review := BattleReview.new(db)
	review.background = false
	var options := GameOptions.new()
	var records := RecordBook.load_local("user://review-records.json")
	var replay := BattleSetup.endless_replay(31, 1, 0)
	var world := BattleSetup.from_replay(db, replay)
	var runner := SimRunner.new(world, false)
	runner.start(SimWorld.TICK_RATE * 60)
	runner.collect()
	world.siege.winner = 1
	review.update(runner, replay, options, true, true, records)
	assert_true(review.logged)
	assert_true(FileAccess.file_exists(BattleReview.PATH))
	# The defeat was written into the world by hand: its re-play does not reach it, so the
	# battle earns no record (test_anticheat.gd checks an honest one).
	assert_eq(records.endless_waves, 0)
	review.update(runner, replay, options, true)
	review.reset()
	assert_false(review.logged)
	var big := FileAccess.open(BattleReview.PATH, FileAccess.WRITE)
	big.store_string("x".repeat(BattleReview.MAX_HISTORY + 10))
	big.close()
	review.update(runner, replay, options, true, false, records)
	assert_true(FileAccess.file_exists(BattleReview.PATH + ".previous"), "history rotates")
	review.report(world, replay, options, PackedStringArray(["test issue"]))
	assert_eq(review.notice, "Report saved in user data")


func test_bug_reports_round_trip_and_reject_bad_files() -> void:
	var replay := BattleSetup.commander_replay(5, 1, 0)
	var saved := BugReport.save(replay, 42, PackedStringArray(["issue"]), Log.log_path, {})
	assert_false(saved.is_empty())
	var loaded := BugReport.load_replay(saved)
	assert_true(loaded != null)
	assert_eq(BugReport.share_copy(saved), "", "only Android copies a report to Downloads")
	var shared := BugReport.share_copy(saved, "user://shared-reports")
	assert_eq(shared, "user://shared-reports".path_join(saved.get_file()))
	assert_eq(FileAccess.get_file_as_string(shared), FileAccess.get_file_as_string(saved))
	assert_eq(loaded.build, BugReport.build_version())
	var bare := "user://bare-replay-%s.json" % EXPECTED_ERROR
	var file := FileAccess.open(bare, FileAccess.WRITE)
	replay.build = "0.0.1"
	file.store_string(replay.to_json())
	file.close()
	assert_eq(BugReport.load_replay(bare).build, "0.0.1", "loads with a build warning")
	var garbage := FileAccess.open(bare, FileAccess.WRITE)
	garbage.store_string("[1]")
	garbage.close()
	assert_eq(BugReport.load_replay("user://missing-%s.json" % EXPECTED_ERROR), null)
	assert_eq(BugReport.load_replay(bare), null)
	assert_eq(BugReport._tail(""), "")
	assert_eq(BugReport._tail("user://missing.log"), "")


func test_logger_levels_and_threshold() -> void:
	var previous := Log.min_level
	Log.debug("test", "debug line")
	Log.info("test", "info line")
	Log.warn("test", "warning line")
	var errors := Log.error_count
	Log.error("test", "an error the test provokes " + EXPECTED_ERROR)
	assert_eq(Log.error_count, errors + 1)
	Log.min_level = Log.Level.ERROR
	Log.info("test", "filtered")
	Log.min_level = previous
	assert_false(Log.log_path.is_empty())


func test_runner_hands_commands_over_between_jobs() -> void:
	var world := BattleSetup.open_field(db, 3, {&"pikeman": 2}, {&"archer": 2})
	var runner := SimRunner.new(world)
	runner.start(5)
	assert_true(runner.is_running())
	var squad := world.squads[0].id
	assert_true(
		runner.queue_command(MoveCommand.create(10, PackedInt32Array([squad]), Vector2(900, 200)))
	)
	runner.collect()
	runner.start(0)
	assert_false(runner.is_running())
	assert_true(runner.drain_diagnostics() is PackedStringArray)


func _roster_id(state: CampaignState, kind: String) -> int:
	for row in state.roster:
		if str(row["kind"]) == kind:
			return DataConvert.to_int(row["id"])
	return -1
