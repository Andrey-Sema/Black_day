extends "res://tests/sim/defense_scene_case.gd"
## The Options toggle "Battles on the C++ core" starts an admitted campaign defense on the
## C++ owner without the launch flags, as the flags do; off, the battle stays on GDScript.


func _open_with_option(enabled: Variant, demo: bool = false) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = false
	scene.experimental_assault = false
	scene._hud.menu.allow_quit = false
	scene._story.demo = demo
	scene._hud.menu.demo = demo
	scene._hud.story.demo = demo
	if enabled == null:
		scene._hud.options = GameOptions.new()
	tree.root.add_child(scene)
	await _frames(3)
	var hud := scene._hud
	hud.menu.hide()
	if enabled is bool:
		hud.options.native_battles = DataConvert.to_bool(enabled)
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	scene._story.dirty = true
	await _frames(2)
	hud.story._select("raven_keep")
	hud.story._deploy.pressed.emit()
	await _frames(3)
	scene.ticker.paused = true
	await _advance()


func _close() -> void:
	scene._hud.options.native_battles = false
	scene.queue_free()
	await frames(3)


func test_option_starts_the_defense_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _open_with_option(true)
	assert_true(
		scene.runner != null and scene.runner.live != null, "the option did not ask for C++"
	)
	if scene.runner.live != null:
		assert_false(scene.world.cpp_failed)
		assert_true(scene.runner.live.stopped.is_empty())
	assert_true(DataConvert.to_bool(scene.world.get_meta(&"native_requested", false)))
	await _close()


func test_option_off_keeps_gdscript() -> void:
	await _open_with_option(false)
	assert_true(scene.runner != null and scene.runner.live == null)
	assert_false(DataConvert.to_bool(scene.world.get_meta(&"native_requested", true)))
	await _close()


func test_option_survives_the_options_file() -> void:
	var options := GameOptions.new()
	options.native_battles = true
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_true(copy.native_battles)
	assert_true(GameOptions.new().native_battles)
	copy.apply({})
	assert_true(copy.native_battles, "a settings file without the key uses the default")
	copy.apply({"native_battles": false})
	assert_false(copy.native_battles, "an existing explicit opt-out is not reset")


func test_demo_default_runs_and_resumes_on_cpp_and_f9_names_the_abi() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var path := BattleSave.story_path(PROFILE)
	BattleSave.remove(path)
	await _open_with_option(null, true)
	assert_true(scene.runner.live != null, "a new demo campaign starts on C++ without flags")
	assert_eq(SimRoute.owner_label(scene.world), "Battle: C++")
	if scene.runner.live == null:
		await _close()
		return
	scene.runner.start(4)
	scene.runner.collect()
	var tick := scene.world.tick
	var hud := scene._hud
	hud.menu.open(GameMenu.Mode.PAUSE)
	hud.menu.choose(&"main")
	assert_true(BattleSave.exists(path), "leaving for the title saves the active demo battle")
	hud.menu.choose(&"continue")
	assert_eq(scene.world.tick, tick)
	assert_true(scene.runner.live != null, "Continue restores the C++ owner, not the fallback")
	assert_eq(SimRoute.owner_label(scene.world), "Battle: C++")
	assert_false(BattleSave.exists(path), "only the verified save is consumed")
	if scene.runner.live == null:
		await _close()
		return
	var history := FrameHistory.new()
	scene._review.frame_history = history
	history.observe_runner(scene.runner)
	scene.runner.start(1)
	scene.runner.collect()
	history.observe_runner(scene.runner)
	var old := PackedStringArray()
	if DirAccess.dir_exists_absolute(BugReport.REPORT_DIR):
		old = DirAccess.get_files_at(BugReport.REPORT_DIR)
	scene._start_manual_report(Time.get_ticks_usec())
	var report: Dictionary = {}
	for name: String in DirAccess.get_files_at(BugReport.REPORT_DIR):
		if name not in old and name.ends_with(".json"):
			var blob: Variant = DataConvert.parse_json(
				FileAccess.get_file_as_string(BugReport.REPORT_DIR.path_join(name))
			)
			if blob is Dictionary:
				report = blob
	var perf: Dictionary = report.get("performance", {})
	var route: Dictionary = perf.get("simulation", {})
	var build: Dictionary = route.get("build", {})
	var lib: Dictionary = build.get("native_library", {})
	var versions: Dictionary = lib.get("versions", {})
	var owner: Dictionary = versions.get("NativeSiegeSession", {})
	assert_eq(route.get("mode"), SimRoute.CPP)
	assert_eq(DataConvert.to_int(owner.get("built")), SiegeSession.VERSION)
	assert_eq(DataConvert.to_int(owner.get("expected")), SiegeSession.VERSION)
	await _close()


func test_demo_explains_gdscript_fallback_without_debug_overlay() -> void:
	await _open_with_option(false, true)
	assert_true(scene.runner.live == null)
	var line := SimRoute.owner_label(scene.world)
	assert_true(line.begins_with("Battle: GDScript ("))
	assert_true(line.contains("not requested"))
	await _frames(2)
	assert_true(scene._hud.status.text.contains(UiText.t(line)))
	await _close()
