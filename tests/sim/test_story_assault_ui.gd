extends TestCase
## Exercises the campaign map, preparation and support controls in the real battle scene.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"

var _sandbox: BattleSession


func test_lower_route_launches_expedition_and_support_orders_join_replay() -> void:
	_sandbox = (load(SCENE) as PackedScene).instantiate() as BattleSession
	var hud := _sandbox._hud
	hud.menu.allow_quit = false
	tree.root.add_child(_sandbox)
	await _play(3)
	hud.options.native_battles = false  # The GDScript scene path; C++ orders have their own tests.
	hud.menu.hide()
	var story := _sandbox._story
	story.open = true
	# Boot can restore an unrelated active profile from preceding tests.
	story.profile = StoryProfile.new()
	story.profile.name = "assault_ui_test"
	story.profile.completed = PackedStringArray([_sandbox.db.story.start])
	story.dirty = true
	await _play(2)
	hud.story._select("ridge_pass")
	assert_eq(hud.story._deploy.text, hud.story.tr("Prepare assault"))
	assert_false(hud.story._deploy.disabled)
	hud.story._deploy.pressed.emit()
	await _play(3)
	assert_true(_sandbox._campaign.state.story_assault)
	assert_true(_sandbox.world.attacker_controlled)
	assert_true(
		_sandbox._camera.position.x > _sandbox.world.siege.fortress.x,
		"the camera starts facing the expedition instead of inside the enemy keep"
	)
	assert_true(hud.bar.has_tab(&"army"))
	assert_false(hud.bar.has_tab(&"keep"))
	assert_false(hud.bar.has_tab(&"walls"))
	assert_true(hud.engines.visible, "preparation shows the expedition camp")
	assert_false(hud.engines._combat.is_visible_in_tree(), "preparation cannot order engines")
	assert_eq(hud.campaign_panel._advance.text, "Launch the assault")

	_sandbox.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _play(3)
	assert_eq(_sandbox._campaign.state.phase, CampaignState.Phase.ASSAULT)
	assert_true(hud.engines.visible)
	assert_true(hud.reinforce.visible)
	var siege := _sandbox.world.siege
	assert_eq(_sandbox._soldiers.palette_pair.y, _sandbox._campaign.state.heraldry)
	var id := hud.engines.selected_engine()
	assert_eq(hud.engines._engine_highlight.size(), 37, "selected engine is visible on the field")
	var section := siege.fortress.segments[siege.fortress.gate_index]
	var aim := BattleSpace.project(siege.fortress.center(section), siege.fortress.height)
	if id >= 0:
		hud.engines._aim.pressed.emit()
		assert_true(hud.engines.aiming)
		var point := _sandbox.get_global_transform_with_canvas() * aim
		_mouse(point, true)
		_mouse(point, false)
		await _play(3)
		assert_false(hud.engines.aiming)
		assert_eq(_sandbox.replay.commands.size(), 1)
		if not _sandbox.replay.commands.is_empty():
			assert_true(_sandbox.replay.commands[0] is AssaultPlayerCommand)
		hud.engines._aim.pressed.emit()
		_touch(point, true)
		_touch(point, false)
		await _play(3)
		assert_false(hud.engines.aiming)
		assert_eq(_sandbox.replay.commands.size(), 2, "a tap also sends a replayable engine order")
		hud.engines._hold.pressed.emit()
		await _play(2)
		assert_eq(_sandbox.replay.commands.size(), 3, "hold can queue even on tactical pause")
	else:
		assert_true(false, "an engine is available to command")

	var hire := hud.reinforce._buttons.get(&"militia") as Button
	assert_true(hire != null and not hire.disabled, "reinforcement is offered at the front")
	if hire != null and not hire.disabled:
		hud.reinforce._toggle.pressed.emit()
		await _play(1)
		assert_true(hire.is_visible_in_tree())
		hire.pressed.emit()
		await _play(3)
		assert_eq(_sandbox.replay.commands.size(), 4)

	_check_expedition_save(id)
	await _play(2)
	siege = _sandbox.world.siege
	assert_true(hud.engines._purchase.disabled, "starter engines fill the camp slots")
	if id >= 0:
		_sandbox.runner.collect()
		siege.get_machine(id).destroy()
		await _play(3)
		assert_false(hud.engines._purchase.disabled)
		hud.engines._purchase.pressed.emit()
		await _play(2)
		assert_eq(_sandbox.replay.commands.size(), 5, "buying a replacement joins the replay")

	hud.menu.open(GameMenu.Mode.PAUSE)
	await _play(2)
	assert_false(hud.engines.visible, "menu covers expedition orders")
	assert_false(hud.reinforce.visible, "menu covers expedition hires")
	_sandbox.queue_free()
	await frames(3)


func _check_expedition_save(engine_id: int) -> void:
	# Apply the replayed engine orders and hire, without waiting on wall-clock game time.
	_sandbox.runner.collect()
	_sandbox.runner.start(2)
	_sandbox.runner.collect()
	var before := _sandbox.world
	var count := _sandbox.replay.commands.size()
	var checksum := before.checksum()
	var machine := before.siege.get_machine(engine_id)
	var ordered := machine != null and machine.player_ordered
	assert_eq(before.assault_player.hired.size(), 1)
	_sandbox._save_battle()
	var path := BattleSave.story_path(_sandbox._story.profile.name)
	var saved := BattleSave.read(path)
	assert_true(saved != null and saved.tick == before.tick, "save was written in the story slot")
	if saved == null:
		return
	var state := CampaignCodec.decode(saved.campaign, _sandbox.db, true)
	assert_true(_sandbox._valid_save(saved, state, true))
	saved.replay.setup.erase("story_assault")
	assert_false(_sandbox._valid_save(saved, state, true), "the defense replay cannot resume here")
	assert_true(_sandbox._load_battle(path, true), "the assault resumes from its signed save")
	assert_true(_sandbox.world != before)
	assert_true(_sandbox.world.attacker_controlled and _sandbox._campaign.state.story_assault)
	assert_eq(_sandbox._campaign.state.story_id, "ridge_pass")
	assert_eq(_sandbox.replay.commands.size(), count)
	assert_eq(_sandbox.world.checksum(), checksum)
	var restored := _sandbox.world.siege.get_machine(engine_id)
	assert_true(restored != null and restored.player_ordered == ordered)


func _mouse(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.position = at
	event.pressed = down
	_sandbox.call("_unhandled_input", event)


func _touch(at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	event.pressed = down
	_sandbox.call("_unhandled_input", event)


func _play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(_sandbox) and DisplayServer.get_name() == "headless":
			_sandbox.call("_on_frame_pre_draw")


func test_map_launch_deadline_dawn_and_profile_resume_without_retry() -> void:
	_sandbox = (load(SCENE) as PackedScene).instantiate() as BattleSession
	var hud := _sandbox._hud
	hud.menu.allow_quit = false
	tree.root.add_child(_sandbox)
	await _play(3)
	hud.options.native_battles = false  # The GDScript scene path; C++ orders have their own tests.
	hud.menu.hide()
	var story := _sandbox._story
	story.open = true
	story.profile = StoryProfile.new()
	story.profile.name = "assault_dawn_ui"
	story.profile.completed.append(_sandbox.db.story.start)
	story.dirty = true
	await _play(2)
	hud.story._select("ridge_pass")
	hud.story._deploy.pressed.emit()
	await _play(3)
	_sandbox.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _play(3)
	_sandbox.runner.collect()
	# Injecting a shorter deadline is not an order in the battle witness.
	_sandbox._campaign.state.verified = false
	_sandbox.world.siege.assault_end = _sandbox.world.tick + 1
	_sandbox.runner.start(1)
	_sandbox.runner.collect()
	await _play(3)
	assert_eq(_sandbox._campaign.state.day, 2)
	assert_eq(_sandbox._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_eq(hud.campaign_panel._advance.text, "Launch the assault")
	assert_false(hud.campaign_panel._retry.visible)
	assert_true(hud.engines.visible and not story.open)
	var loaded := StoryFlow.new()
	loaded.bind(_sandbox.db)
	var campaign := CampaignFlow.new()
	loaded.request("profile", "assault_dawn_ui")
	loaded.process(campaign)
	assert_true(loaded.profile.battle != null)
	if loaded.profile.battle != null:
		assert_eq(loaded.profile.battle.day, 2)
		assert_eq(loaded.profile.battle.phase, CampaignState.Phase.MORNING)
		loaded.request("deploy", "ridge_pass")
		assert_true(loaded.process(campaign))
		assert_eq(campaign.state.day, 2)
	_sandbox.queue_free()
	await frames(3)
