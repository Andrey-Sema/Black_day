extends TestCase
## Drive the real scene with the same application notifications as Godot's Android renderer.

const SCENE := preload("res://scenes/sandbox/battle_sandbox.tscn")
const PROFILE := "android_lifecycle_test"
const TOUCH_EVENTS := preload("res://tests/unit/test_touch_gesture.gd")

var _battle: BattleSession


func before_each() -> void:
	_clean_saves()


func after_each() -> void:
	await _close()
	_clean_saves()


func test_suspension_discards_only_unsimulated_time_and_keeps_tactical_pause() -> void:
	_commander()
	_step(3)
	var tick := _battle.world.tick
	_battle.runner.schedule(5)
	_battle.ticker.time_scale = 3.0
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_frame(60.0)
	assert_eq(_battle.world.tick, tick, "background frame must not execute queued or elapsed ticks")
	assert_eq(_battle.runner.backlog(), 0, "discard unstarted background ticks")
	var save := BattleSave.read()
	assert_true(save != null and save.latest and save.tick == tick, "signed suspension snapshot")
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_eq(
		BattleSave.read().tick if BattleSave.exists() else -1, tick, "duplicate suspend is a no-op"
	)
	var clipped := _battle.ticker.dropped_ticks
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_true(BattleSave.exists(), "wait for the first usable foreground frame before retiring")
	_frame(60.0)
	assert_eq(_battle.world.tick, tick, "discard first resume delta")
	assert_eq(_battle.ticker.dropped_ticks, clipped, "resuming is not a dropped-tick spike")
	assert_eq(_battle.ticker.time_scale, 3.0)
	assert_false(BattleSave.exists(), "a living session has no stale recovery save")
	_frame(0.100)
	assert_true(_battle.world.tick > tick, "normal time advances again")

	_battle.ticker.paused = true
	tick = _battle.world.tick
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_frame(60.0)
	_frame(0.100)
	assert_true(_battle.ticker.paused, "preserve a pre-existing tactical pause")
	assert_eq(_battle.world.tick, tick)


func test_focus_title_and_existing_manual_save_are_not_touched() -> void:
	_commander()
	_step(3)
	_battle.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_false(BattleSave.exists(), "mere focus loss is not suspension")
	_frame(0.200)
	assert_true(_battle.world.tick > 3, "focus loss does not stop desktop battle time")
	_battle.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	var manual := BattleSave.read()
	assert_true(manual != null and manual.latest, "normal desktop close saves as before")
	var bytes := FileAccess.get_file_as_bytes(BattleSave.PATH)
	_frame(0.200)
	_battle._hud.menu.open(GameMenu.Mode.PAUSE)
	_suspend_and_render()
	assert_eq(
		FileAccess.get_file_as_bytes(BattleSave.PATH), bytes, "never overwrite an explicit save"
	)
	assert_true(BattleSave.read().latest, "do not change its journal trust either")

	var corrupt := "existing damaged save"
	var file := FileAccess.open(BattleSave.PATH, FileAccess.WRITE)
	file.store_string(corrupt)
	file.close()
	_suspend_and_render()
	assert_eq(FileAccess.get_file_as_string(BattleSave.PATH), corrupt, "leave damaged files alone")

	BattleSave.remove()
	_battle._hud.menu.open(GameMenu.Mode.MAIN)
	_suspend_and_render()
	assert_false(BattleSave.exists(), "a battlefield behind the title is not a live session")


func test_ready_worker_events_and_replaced_recovery_survive_resume() -> void:
	_commander()
	_battle.runner.start(1)
	await _await_ready()
	# A presentation sentinel models an event already published by the finished worker.
	# Its presence does not depend on starting army balance or change the simulated world.
	var marker := SimEvent.new()
	_battle.runner._job_events.append(marker)
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_true(BattleSave.exists(), "suspension saves the finished worker's tick")
	assert_eq(_battle.world.tick, 1)
	var events := _battle.runner.collect()
	assert_true(events.has(marker), "saving did not consume the finished worker's display events")

	var replay := BattleSetup.commander_replay(547, 0, 0)
	var world := BattleSetup.from_replay(_battle.db, replay)
	assert_eq(BattleSave.write(world, replay, 1, "", ""), OK)
	var bytes := FileAccess.get_file_as_bytes(BattleSave.PATH)
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_frame(0.001)
	assert_eq(
		FileAccess.get_file_as_bytes(BattleSave.PATH), bytes, "fingerprint guards a replacement"
	)


func test_suspend_clears_contacts_and_survives_surface_resize_without_restarting() -> void:
	_boot(true)
	_battle._hud.menu.choose(&"commander")
	_frame(0.0)
	_battle.selection.select_ids(_first_team_ids())
	var hud := _battle._hud
	var orders: BattleOrders = _battle.get("_orders")
	var receiver: BattleSandboxInput = _battle.get("_battle_input")
	var screen := tree.root.get_visible_rect().get_center()
	orders.armed_action = &"set_rally_point"
	hud.touch.arm_order()
	tree.root.push_input(TOUCH_EVENTS.contact(0, screen, true), true)

	var world := _battle.world
	var view := tree.root.size
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_true(receiver._pending_input.is_empty(), "suspension cancels touch without FocusOut")
	assert_eq(orders.armed_action, &"")
	assert_eq(hud.touch.mode, TouchBar.Mode.CAMERA)
	tree.root.size = Vector2i(1200, 800)
	assert_eq(tree.root.size, Vector2i(1200, 800), "the test resized the headless surface")
	tree.root.push_input(TOUCH_EVENTS.contact(0, screen, false), true)
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_frame(60.0)
	assert_true(_battle.world == world, "the changed viewport does not rebuild the battle")
	assert_eq(world.tick, 0)
	assert_true(_battle.replay.commands.is_empty(), "the resumed surface did not execute a touch")
	tree.root.size = view


func test_native_suspend_restarts_through_signed_story_continue() -> void:
	if not NativeBridge.available():
		return
	_boot()
	_battle.require_native = true
	_battle._hud.menu.choose(&"story")
	_battle._story.request("profile", PROFILE)
	_battle._story.request("deploy", _battle.db.story.start)
	_frame(0.0)
	_battle._campaign.receive("advance", "")
	_frame(0.0)
	assert_true(_battle.runner.live != null, "the real Act I defense needs the C++ owner")
	if _battle.runner.live == null:
		return
	_step(12)
	var order := MoveCommand.create(
		_battle.world.tick + 1, _first_team_ids(), _battle.world.squads[0].anchor + Vector2(15, 0)
	)
	_battle.call("_submit", order)
	assert_true(not _battle.replay.commands.is_empty(), "a real order was accepted")
	_step(3)
	# A finished worker not yet collected is the usual cut while switching apps.
	_battle.runner.start(2)
	await _await_ready()
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	var path := BattleSave.story_path(PROFILE)
	var save := BattleSave.read(path)
	assert_true(save != null, "a live battle persists when there is no manual save")
	if save == null:
		return
	assert_true(save.latest and save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	assert_eq(save.tick, 17)
	assert_eq(save.profile_name, PROFILE)
	assert_eq(save.replay.commands.size(), 1)
	var proof := BattleSave.Proof.claim(_battle.world)
	assert_eq(save.checksum, proof)
	assert_false(BattleSave.exists(), "story suspension does not use the standalone slot")

	await _close()  # stand-in for a process the OS discards while backgrounded
	_boot()
	_battle.require_native = true
	assert_eq(_battle._story.profile.name, PROFILE)
	_battle._hud.menu.choose(&"continue")
	assert_eq(_battle.world.tick, save.tick)
	assert_true(_battle.runner.live != null, "Continue restored the C++ owner, not a fallback")
	assert_eq(BattleSave.Proof.claim(_battle.world), proof)
	assert_false(BattleSave.exists(path), "normal verified Continue consumes the slot")
	_frame(0.101)
	assert_true(_battle.world.tick > save.tick)


func _boot(mobile: bool = false) -> void:
	_battle = SCENE.instantiate() as BattleSession
	_battle._hud.mobile_controls = mobile
	_battle._hud.menu.allow_quit = false
	tree.root.add_child(_battle)
	_battle.set_process(false)  # inject exact deltas rather than unit/machine-dependent wall time


func _commander() -> void:
	_boot()
	_battle._hud.menu.choose(&"commander")


func _step(count: int) -> void:
	_battle.runner.start(count)
	_battle.runner.collect()


func _frame(delta: float) -> void:
	_battle.call("_process", delta)
	_battle.call("_on_frame_pre_draw")
	_battle.runner.collect()


func _suspend_and_render() -> void:
	_battle.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_battle.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_frame(0.0)


func _await_ready() -> void:
	for i in 32:
		if _battle.runner.is_ready():
			return
		await frames(1)
	assert_true(_battle.runner.is_ready(), "worker should finish the fixed two ticks")


func _first_team_ids() -> PackedInt32Array:
	for squad in _battle.world.squads:
		if squad.team == 0:
			return PackedInt32Array([squad.id])
	return PackedInt32Array()


func _close() -> void:
	if is_instance_valid(_battle):
		_battle.queue_free()
		await frames(3)


func _clean_saves() -> void:
	BattleSave.remove()
	BattleSave.remove(BattleSave.story_path(PROFILE))
	var path := StoryFlow.DIRECTORY % PROFILE
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	SaveJournal.forget(path)
	var options := GameOptions.load_local()
	options.story_profile = "default"
	options.save_local()
