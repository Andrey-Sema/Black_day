extends TestCase
## Admission is a scene responsibility: a missing owner must never tick the script world
## when Act I explicitly requires C++. Other modes keep their existing fallback.


class QuietSession:
	extends BattleSession
	var logged_message: String = ""
	var test_input: BattleSandboxInput

	func _log_native_error(message: String) -> void:
		logged_message = message

	func _request_action(action: StringName) -> void:
		if test_input != null:
			test_input.request_action(action)

	func _new_battle() -> void:
		if scenario == 1:
			replay = BattleSetup.commander_replay(314, 1, 0)
			world = BattleSetup.from_replay(db, replay)
			runner = _make_runner()

	func _open_scenario() -> void:
		# Use the same restore handoff as the sandbox, without rebuilding its art.
		if _resume != null:
			replay = _resume.replay
			world = _restored_world
			_resume = null
			_restored_world = null
			runner = _make_runner()


class RefusalSandbox:
	extends "res://src/view/battle_sandbox.gd"

	const EXPECTED_REFUSAL: String = "Native battle refused: native code switched off (--no-native)"
	var expected_refusals: int = 0

	func _log_native_error(message: String) -> void:
		if message == EXPECTED_REFUSAL:
			expected_refusals += 1
		else:
			super._log_native_error(message)


func _raven() -> QuietSession:
	var scene := QuietSession.new()
	scene.add_child(scene._hud)
	scene.add_child(scene._soldiers)
	scene.add_child(scene._feedback)
	scene.add_child(scene._hover)
	tree.root.add_child(scene)
	scene._hud.build(InputConfig.new())
	scene.db = GameDB.load_default(SimWorld.TICK_RATE)
	scene.scenario = 0
	scene.experimental_defense = false
	scene.experimental_assault = false
	var state := StoryProfile.new().prepare(scene.db, "raven_keep")
	assert_true(state != null)
	if state == null:
		return scene
	assert_true(CampaignBattle.begin(state, false))
	scene._campaign.state = state
	var replay := CampaignBattle.scenario(state, scene.db)
	scene.world = BattleSetup.from_replay(scene.db, replay)
	scene._story.open = false
	scene._hud.menu.hide()
	scene.ticker.paused = false
	return scene


func test_require_native_refusal_is_visible_and_never_schedules_a_script_tick() -> void:
	var scene := _raven()
	scene.require_native = true
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	scene.runner = scene._make_runner()
	NativeBridge.enabled = was_enabled
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.tick, 0)
	assert_eq(scene._native_error, "native code switched off (--no-native)")
	assert_eq(scene.logged_message, "Native battle refused: %s" % scene._native_error)
	assert_true(scene._native_error_label.visible)
	assert_true(
		(
			scene._native_error_label.text.contains("native")
			or scene._native_error_label.text.contains("натив")
		)
	)
	var overlay := BattleHud.heading("test", scene.world, scene.ticker, 0, 0, true)
	assert_true(overlay.contains(UiText.t("Battle: stopped (%s)") % UiText.t(scene._native_error)))
	# Check both the frame scheduler and the pre-draw dispatch, even if the pause
	# key has been toggled: neither may send a tick to a script fallback.
	scene._schedule_ticks(1.0)
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 0)
	assert_eq(scene.runner.backlog(), 0)
	scene.free()


func test_without_requirement_existing_script_fallback_still_ticks() -> void:
	var scene := _raven()
	scene.require_native = false
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live == null)
	assert_eq(scene._native_error, "")
	assert_true(scene._native_error_label == null or not scene._native_error_label.visible)
	assert_true(SimRoute.owner_label(scene.world).begins_with("Battle: GDScript ("))
	scene.runner.start(1)
	scene.runner.collect()
	NativeBridge.enabled = was_enabled
	assert_eq(scene.world.tick, 1)
	scene.free()


func test_requirement_does_not_apply_to_other_acts_or_preparations() -> void:
	var scene := _raven()
	scene.require_native = true
	assert_true(scene._requires_native(scene._campaign.state))
	scene._campaign.state.story_id = "ash_citadel"
	assert_false(scene._requires_native(scene._campaign.state))
	scene._campaign.state.story_id = "raven_keep"
	scene._campaign.state.phase = CampaignState.Phase.MORNING
	assert_false(scene._requires_native(scene._campaign.state))
	assert_false(scene._requires_native(null))
	scene.free()


func test_required_mode_leaves_standalone_and_act_two_on_their_normal_path() -> void:
	var scene := _raven()
	scene.require_native = true
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	# An unfinished Act I battle can stay in the profile while standalone is open.
	scene.scenario = 1
	var standalone := BattleSetup.commander_replay(314, 1, 0)
	scene.world = BattleSetup.from_replay(scene.db, standalone)
	assert_true(scene._requires_native(scene._campaign.state))
	_assert_script_tick(scene)
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray(["bellfoundry"])
	var second_act := profile.prepare(scene.db, "ash_citadel")
	assert_true(second_act != null)
	if second_act != null:
		assert_true(CampaignBattle.begin(second_act, false))
		scene.scenario = 0
		scene._campaign.state = second_act
		scene.world = BattleSetup.from_replay(
			scene.db, CampaignBattle.scenario(second_act, scene.db)
		)
		_assert_script_tick(scene)
	NativeBridge.enabled = was_enabled
	scene.free()


func _assert_script_tick(scene: QuietSession) -> void:
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live == null)
	assert_eq(scene._native_error, "")
	assert_true(SimRoute.owner_label(scene.world).begins_with("Battle: GDScript ("))
	scene.runner.start(1)
	scene.runner.collect()
	assert_eq(scene.world.tick, 1)
	assert_eq(scene.world.cpp_ticks, 0)


func test_strict_refusal_and_overlay_use_the_russian_translation() -> void:
	var locale := TranslationServer.get_locale()
	var scene := _raven()
	TranslationServer.set_locale("ru")
	scene.require_native = true
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	scene.runner = scene._make_runner()
	assert_eq(
		scene._native_error_label.text, "Бой C++ не запущен: нативный код отключён (--no-native)"
	)
	var overlay := BattleHud.heading("test", scene.world, scene.ticker, 0, 0, true)
	assert_true(overlay.ends_with("Бой: остановлен (нативный код отключён (--no-native))"), overlay)
	NativeBridge.enabled = was_enabled
	TranslationServer.set_locale(locale)
	scene.free()


func test_an_admitted_owner_that_stops_does_not_look_like_a_fallback() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var locale := TranslationServer.get_locale()
	var scene := _raven()
	TranslationServer.set_locale("ru")
	scene.require_native = false
	scene.experimental_defense = true
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live != null)
	if scene.runner.live != null:
		assert_eq(UiText.t(SimRoute.owner_label(scene.world)), "Бой: C++")
		scene.runner.live._halt(scene.world, "could not open the scene display")
		scene._review_battle()
		assert_eq(
			UiText.t(SimRoute.owner_label(scene.world)),
			"Бой: остановлен (бой C++ остановился на тике 0: не удалось открыть отображение боя)"
		)
	TranslationServer.set_locale(locale)
	scene.free()


func test_strict_assault_distinguishes_preparation_refusal_and_a_runtime_stop() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var locale := TranslationServer.get_locale()
	var scene := _raven()
	TranslationServer.set_locale("en")
	if not OS.get_cmdline_user_args().has("--require-native"):
		scene.require_native = true
	assert_true(scene.require_native)
	var profile := StoryProfile.new()
	profile.completed = PackedStringArray([scene.db.story.start])
	var state := profile.prepare(scene.db, "ridge_pass")
	assert_true(state != null)
	if state != null:
		_assert_assault_lifecycle(scene, state)
	TranslationServer.set_locale(locale)
	scene.free()


func _assert_assault_lifecycle(scene: QuietSession, state: CampaignState) -> void:
	scene._campaign.state = state
	NativeBridge.enabled = false
	_open_campaign_world(scene)
	assert_eq(state.phase, CampaignState.Phase.MORNING)
	assert_true(scene.runner.live == null)
	assert_eq(scene._native_error, "", "preparation never needs a combat owner")
	assert_true(scene._native_error_label == null)
	assert_true(CampaignBattle.begin(state, false))
	_open_campaign_world(scene)
	assert_true(scene.runner.live == null)
	assert_eq(scene.world.tick, 0)
	assert_eq(scene._native_error, "native code switched off (--no-native)")
	assert_true(scene.logged_message.begins_with("Native battle refused:"))
	NativeBridge.enabled = true
	_open_campaign_world(scene)
	assert_true(scene.runner.live != null, scene._native_error)
	if scene.runner.live == null:
		return
	assert_true(scene.world.attacker_controlled)
	assert_eq(scene._native_error, "")
	assert_eq(SimRoute.owner_label(scene.world), "Battle: C++")
	scene.runner.start(1)
	scene.runner.collect()
	assert_eq(scene.world.cpp_ticks, 1)
	scene.runner.live._halt(scene.world, "display frame does not match the applied world")
	scene._review_battle()
	var expected := "Native siege stopped at tick 1: display frame does not match the applied world"
	assert_eq(scene._native_error, expected)
	assert_eq(scene.logged_message, expected)
	assert_eq(scene._native_error_label.text, expected)
	assert_true(scene._native_error_label.visible)
	assert_eq(SimRoute.owner_label(scene.world), "Battle: stopped (%s)" % expected)
	scene.ticker.paused = false
	scene._schedule_ticks(1.0)
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 1, "a runtime failure cannot switch to GDScript")


func _open_campaign_world(scene: QuietSession) -> void:
	scene.replay = CampaignBattle.scenario(scene._campaign.state, scene.db)
	scene.world = BattleSetup.from_replay(scene.db, scene.replay)
	scene.runner = scene._make_runner()


func test_stopped_owner_can_be_left_without_leaking_its_pause_or_reason() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var scene := _raven()
	scene.require_native = true
	var campaign := scene._campaign
	campaign.db = scene.db
	campaign.state = StoryProfile.new().prepare(scene.db, scene.db.story.start)
	assert_true(campaign.state != null)
	if campaign.state == null:
		scene.free()
		return
	_open_campaign_world(scene)
	campaign.receive("advance", "")
	assert_true(campaign.process(scene.world, scene._hud.commander_menu))
	assert_false(campaign.retry.is_empty())
	_open_campaign_world(scene)
	assert_true(scene.runner.live != null, scene._native_error)
	if scene.runner.live != null:
		_assert_stop_exit(scene)
	scene.free()


func _assert_stop_exit(scene: QuietSession) -> void:
	var campaign := scene._campaign
	var stopped_world := scene.world
	var stopped_state := campaign.state
	scene.runner.start(1)
	scene.runner.collect()
	assert_eq(stopped_world.cpp_ticks, 1)
	scene.runner.live._halt(stopped_world, "test stop before retry")
	scene._review_battle()
	assert_true(scene.ticker.paused)
	assert_true(scene._native_error_label.visible)
	scene.test_input = BattleSandboxInput.new(scene, BattleOrders.new(), SiegeRequests.new())
	scene._hud.menu_requested.connect(scene._menu_action)
	var menu := scene._hud.menu
	menu.open(GameMenu.Mode.PAUSE)
	menu.choose(&"restart")
	scene.test_input.flush()
	assert_true(campaign.requests.has(PackedStringArray(["retry", ""])))
	# The existing campaign flow does not consume Retry while an owner is stopped.
	# This reproduces the boundary without silently retrying in the client.
	assert_false(campaign.process(stopped_world, scene._hud.commander_menu, scene.runner.live))
	assert_true(campaign.requests.has(PackedStringArray(["retry", ""])))
	assert_true(campaign.state == stopped_state)
	scene.ticker.paused = false
	scene._schedule_ticks(scene.ticker.get_tick_duration())
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(stopped_world.tick, 1)
	scene._review_battle()
	menu.open(GameMenu.Mode.MAIN)
	menu.choose(&"commander")
	assert_eq(scene.scenario, 1)
	assert_true(scene.world != stopped_world)
	assert_false(scene.ticker.paused, "the new battle should not inherit the failure's pause")
	assert_false(scene._native_error_label.visible)
	assert_eq(scene._native_error, "")
	assert_true(SimRoute.owner_label(scene.world).begins_with("Battle: GDScript ("))
	scene._schedule_ticks(scene.ticker.get_tick_duration())
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 1)
	assert_eq(scene.world.cpp_ticks, 0)
	assert_eq(stopped_world.tick, 1)
	# A second owner stops while a manual pause already exists. Leaving this one
	# must preserve the pause instead of treating it as the failure's own pause.
	scene.ticker.paused = true
	scene.scenario = 0
	_open_campaign_world(scene)
	assert_true(scene.runner.live != null, scene._native_error)
	if scene.runner.live == null:
		return
	scene.runner.live._halt(scene.world, "test stop during a tactical pause")
	scene._review_battle()
	menu.open(GameMenu.Mode.MAIN)
	menu.choose(&"commander")
	assert_eq(scene.scenario, 1)
	assert_eq(scene._native_error, "")
	assert_true(scene.ticker.paused, "a normal tactical pause remains the player's choice")


func test_continue_keeps_a_refused_story_save_and_does_not_redeploy() -> void:
	const PROFILE := "require_native_continue_check"
	var scene := _raven()
	var story := scene._story
	var state := scene._campaign.state
	var replay := CampaignBattle.scenario(state, scene.db)
	var path := BattleSave.story_path(PROFILE)
	var reason := "native code switched off (--no-native)"
	story.profile.name = PROFILE
	story.profile.battle = state
	story.open = true
	story.notice = "keep the existing story notice"
	scene._campaign.notice = "keep the existing campaign notice"
	scene.require_native = true
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	scene.runner = scene._make_runner()
	assert_eq(scene._native_error, reason, "an earlier refusal has the same reason")
	var encoded := CampaignCodec.encode(state)
	assert_eq(BattleSave.write(scene.world, replay, 0, encoded, "", path, PROFILE), OK)
	var original := FileAccess.get_file_as_string(path)
	scene._continue_story()
	assert_eq(scene._native_error, reason)
	assert_true(scene._native_error_label.visible)
	assert_true(story.open)
	assert_eq(story.notice, "keep the existing story notice")
	assert_eq(scene._campaign.notice, "keep the existing campaign notice")
	assert_true(scene._campaign.state == state)
	assert_false(story.process(scene._campaign), "a refusal must not queue a fresh deploy")
	assert_true(BattleSave.exists(path))
	assert_eq(FileAccess.get_file_as_string(path), original)
	# An invalid slot is not a new strict refusal, even while the previous error
	# still holds the old world. Ordinary Continue handling remains available.
	assert_eq(BattleSave.write(scene.world, replay, 0, encoded, "", path, "other"), OK)
	scene._continue_story()
	assert_eq(story.notice, "The saved battle cannot be loaded on this version.")
	assert_true(story.process(scene._campaign), "an invalid save can still return to the story")
	scene._schedule_ticks(1.0)
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 0, "ignore stale errors for routing, not for ticking")
	NativeBridge.enabled = was_enabled
	BattleSave.remove(path)
	scene.free()


func test_required_flag_requests_an_owner_without_experimental_flags() -> void:
	# The suite also runs --no-native. In that mode the negative test above is
	# authoritative; the positive owner case needs the real native library.
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var scene := _raven()
	if not OS.get_cmdline_user_args().has("--require-native"):
		scene.require_native = true
	assert_true(scene.require_native)
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live != null, scene._native_error)
	assert_eq(scene._native_error, "")
	if scene.runner.live != null:
		scene.runner.start(1)
		scene.runner.collect()
		assert_eq(scene.world.cpp_ticks, 1)
		assert_eq(scene.world.tick, 1)
	scene.free()


func test_continue_retries_a_real_native_save_without_losing_its_tick() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	const PROFILE := "require_native_restore_check"
	var scene := _raven()
	scene.require_native = true
	var state := scene._campaign.state
	var story := scene._story
	story.profile.name = PROFILE
	story.profile.battle = state
	story.adopt(scene._campaign, state, "")
	scene.replay = CampaignBattle.scenario(state, scene.db)
	scene._hud.menu_requested.connect(scene._menu_action)
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live != null, scene._native_error)
	if scene.runner.live == null:
		scene.free()
		return
	scene.runner.start(1)
	scene.runner.collect()
	var first_runner := scene.runner
	var first_owner := scene.world.cpp_owner
	var menu := scene._hud.menu
	menu.open(GameMenu.Mode.PAUSE)
	menu.choose(&"save")
	var path := BattleSave.story_path(PROFILE)
	var save := BattleSave.read(path)
	assert_true(save != null)
	if save == null:
		BattleSave.remove(path)
		scene.free()
		return
	assert_eq(save.tick, 1)
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	var original := FileAccess.get_file_as_string(path)
	story.open = true
	menu.open(GameMenu.Mode.MAIN, true)
	NativeBridge.enabled = false
	menu.choose(&"continue")
	NativeBridge.enabled = true
	assert_true(scene._native_error_label != null and scene._native_error_label.visible)
	assert_eq(scene._native_error, "native code switched off (--no-native)")
	assert_true(scene.runner == first_runner and scene.world.cpp_owner == first_owner)
	assert_eq(scene.world.tick, save.tick)
	assert_eq(FileAccess.get_file_as_string(path), original)
	menu.open(GameMenu.Mode.MAIN, true)
	menu.choose(&"continue")
	assert_false(BattleSave.exists(path), "only the successful Continue consumes the slot")
	assert_true(scene.runner != first_runner and scene.world.cpp_owner != first_owner)
	assert_true(scene.runner.live != null and scene.world.cpp_owner != null)
	assert_eq(scene._native_error, "")
	assert_true(scene._native_error_label != null and not scene._native_error_label.visible)
	assert_eq(SimRoute.owner_label(scene.world), "Battle: C++")
	assert_eq(scene.world.tick, save.tick)
	assert_eq(scene.world.cpp_ticks, save.tick)
	assert_eq(BattleSave.Proof.claim(scene.world), save.checksum)
	scene.runner.schedule(1)
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, save.tick + 1)
	assert_eq(scene.world.cpp_ticks, save.tick + 1)
	BattleSave.remove(path)
	scene.free()


func test_default_flag_matches_the_actual_command_line() -> void:
	var scene := _raven()
	assert_eq(scene.require_native, OS.get_cmdline_user_args().has("--require-native"))
	scene.free()


func test_title_and_story_map_reach_a_deliberate_refusal_without_starting_a_battle() -> void:
	const PROFILE := "require_native_new_encounter_check"
	var scene := RefusalSandbox.new()
	var hud := scene._hud
	hud.menu.allow_quit = false
	if not OS.get_cmdline_user_args().has("--require-native"):
		scene.require_native = true
	assert_true(scene.require_native)
	tree.root.add_child(scene)
	await frames(2)
	scene._battle_input.show_debug = true
	var story := scene._story
	story.profile = StoryProfile.new()
	story.profile.name = PROFILE
	story.dirty = true
	assert_true(story.profile.completed.is_empty())
	hud.menu.choose(&"story")
	await frames(2)
	var first_stage := scene.db.story.start
	hud.story._select(first_stage)
	assert_false(hud.story._deploy.disabled)
	hud.story._deploy.pressed.emit()
	await frames(2)
	assert_eq(scene._campaign.state.story_id, first_stage)
	assert_eq(scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_eq(scene._native_error, "")
	assert_eq(scene.expected_refusals, 0)
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	hud.campaign_panel._advance.pressed.emit()
	await frames(3)
	NativeBridge.enabled = was_enabled
	assert_eq(scene._campaign.state.phase, CampaignState.Phase.ASSAULT)
	assert_true(scene.runner.live == null)
	assert_eq(scene.expected_refusals, 1)
	assert_eq(scene._native_error, "native code switched off (--no-native)")
	assert_true(
		scene._native_error_label != null and scene._native_error_label.is_visible_in_tree()
	)
	if scene._native_error_label != null:
		assert_eq(scene._native_error_label.text, UiText.t(RefusalSandbox.EXPECTED_REFUSAL))
	var stopped := "Battle: stopped (%s)" % scene._native_error
	assert_true(hud.status.text.contains(UiText.t(stopped)), hud.status.text)
	scene.ticker.paused = false
	scene._schedule_ticks(scene.ticker.get_tick_duration())
	scene._on_frame_pre_draw()
	scene.runner.collect()
	assert_eq(scene.world.tick, 0)
	assert_eq(scene.world.cpp_ticks, 0)
	assert_true(story.profile.completed.is_empty(), "the test earns no campaign progress")
	var profile_path := StoryFlow.DIRECTORY % PROFILE
	if FileAccess.file_exists(profile_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(profile_path))
	SaveJournal.forget(profile_path)
	scene.queue_free()
	await frames(2)
