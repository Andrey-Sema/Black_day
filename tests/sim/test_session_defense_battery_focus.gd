extends "res://tests/sim/defense_scene_case.gd"
## The usual paid Raven morning, two actual hostile guns, and one ordinary reload.

const Proof = preload("res://tools/act1_defense_replay.gd")
const SHA = preload("res://src/core/siege_proof.gd")
const REQUEST_TICK := 2800
const FIRING_LIMIT := 2950  # one reload later
const ENGINE := 11


func after_each() -> void:
	if is_instance_valid(scene):
		scene.queue_free()
		await frames(3)


func test_click_overrides_one_shot_and_survives_signed_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var site := await _paid_start()
	if site < 0:
		return
	var original := scene.runner
	var control := _untouched(original)
	if control == null or not await _click_gun(site):
		return
	_step(original, 1)
	var tower := original.world.siege.towers[site] as SiegeTower
	assert_true(original.world.tick < tower.ready_at)
	assert_eq(original.live.owner.frame().commands, 1)
	var resumed := _continue(original)
	if resumed == null:
		return
	_read_shot(original, site, ENGINE)
	_read_shot(resumed, site, ENGINE)
	_read_shot(control, site, -1)  # Without the click, the normal AI shells the troops.
	assert_eq(SHA.claim(original.world), SHA.claim(resumed.world))
	assert_eq(Proof.verify(scene._campaign.state, scene.replay, original.world, 81153), "")


func _paid_start() -> int:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	LeanEnemy.thin(scene.db)
	# The gun outlives the towers' fire until its own foot comes up beside it.
	scene.db.siege.machines[&"ballista"].hp *= 12
	await _frames(3)
	var hud := scene._hud
	hud.options.native_battles = false
	hud.options.awareness = true
	hud.menu.hide()
	var profile := StoryProfile.new()
	profile.name = PROFILE
	scene._story.profile = profile
	var state := profile.prepare(scene.db, "raven_keep")
	StoryBot.prepare(scene.db, state, true)
	var wall := CampaignFort.saved_battle(scene.db, state.fort).fortress
	var site := WallTowerWorks.platform_site(wall, 3)
	assert_eq(StoryBot.buy_tower(scene.db, state, 3, &"catapult", 0), "")
	for _i in 2:
		assert_eq(CampaignFort.change(state, scene.db, A.UPGRADE_RANGE, 3, &"", site), "")
	state = CampaignCodec.decode(CampaignCodec.encode(state), scene.db)
	if state == null or not state.verified:
		fail("The paid morning must remain signed.")
		return -1
	scene._story.adopt(scene._campaign, state, "")
	scene._story.open = false
	scene.ticker.paused = true
	scene._rebuild(FrameHistory.Event.STORY)
	await _frames(2)
	await _advance()
	if scene.runner.live == null:
		fail("The day did not start on the native owner.")
		return -1
	_step(scene.runner, REQUEST_TICK)
	await _frames(2)
	return site


func _untouched(original: SimRunner) -> SimRunner:
	var source := Replay.from_dict(scene.replay.to_dict().duplicate(true))
	var control := SimRunner.new(BattleSetup.from_replay(scene.db, source), false)
	if not control.begin_defense(scene._campaign.state, 81151):
		fail("The exact no-order control must start.")
		return null
	_step(control, REQUEST_TICK)
	assert_eq(SHA.claim(original.world), SHA.claim(control.world))
	return control


func _click_gun(site: int) -> bool:
	var w := scene.world
	var machine := w.siege.get_machine(ENGINE)
	if machine == null or not BatteryFocusCommand.artillery(machine):
		fail("No genuine enemy artillery at the checkpoint.")
		return false
	var tower := w.siege.towers.get(site) as SiegeTower
	if tower == null:
		fail("The paid catapult is missing.")
		return false
	var tick := w.tick + 1
	assert_false(scene.runner.queue_command(BatteryFocusCommand.create(tick, -1, machine.id)))
	assert_false(scene.runner.queue_command(BatteryFocusCommand.create(tick, site, 10000)))
	assert_eq(scene.runner.live.owner.frame().commands, 0)
	scene.call("_center_map", tower.point(w.siege.fortress))
	await _frames(2)
	_click(MarchFortress.tower_foot(w.siege, site))
	await _frames(2)
	var popup := scene._hud.tower_popup
	assert_eq(popup.selected_tower(w.siege), tower)
	var button: Button = popup.get("_focus")
	if not button.is_visible_in_tree():
		fail("The defensive artillery popup did not expose the target control.")
		return false
	button.button_pressed = true
	assert_true(popup.focus_armed())
	var point := SiegeView.machine_position(machine)
	point.y -= 22.0
	scene.call("_center_map", machine.pos)
	await _frames(2)
	assert_eq(SiegePicking.pick_battery_target(w, point), ENGINE)
	_click(point)
	await _frames(2)
	assert_false(popup.focus_armed())
	if scene.replay.commands.size() != 1:
		fail("The painted enemy gun did not submit an accepted order.")
		return false
	assert_eq(
		scene.replay.commands[0].to_dict(), BatteryFocusCommand.create(tick, site, ENGINE).to_dict()
	)
	return true


func _continue(original: SimRunner) -> SimRunner:
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	if save == null or not save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN):
		fail("Expected a real signed native save while the focus is still pending.")
		return null
	assert_eq(save.tick, REQUEST_TICK + 1)
	var world := BattleSetup.from_replay(scene.db, save.replay)
	var resumed := SimRunner.new(world, false)
	if (
		not resumed.begin_defense(scene._campaign.state, 81152)
		or not resumed.live.restore(
			world, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		)
	):
		fail("Continue did not restore the focused but not yet fired battery.")
		return null
	assert_true(
		resumed.live.owner.snapshot().slice(2) == original.live.owner.snapshot().slice(2),
		"exact native state except for the owner generation"
	)
	return resumed


func _read_shot(runner: SimRunner, site: int, target: int) -> void:
	var w := runner.world
	var tower := w.siege.towers[site] as SiegeTower
	while w.tick < FIRING_LIMIT:
		_step(runner, 1)
		for shot in w.siege.shots:
			if shot.origin == tower.point(w.siege.fortress) and shot.start_tick == w.tick:
				assert_true(tower.ready_at > w.tick)
				assert_eq(shot.target_id, target)
				return
	fail("The expected physical shot was not in flight.")


func _step(runner: SimRunner, ticks: int) -> void:
	var expected := runner.world.tick + ticks
	runner.start(ticks)
	runner.collect()
	assert_eq(runner.world.tick, expected)
	assert_eq(runner.world.cpp_ticks, expected)
	assert_eq(runner.live.stopped, "")
	assert_empty(runner.world.validate())


func _click(projected: Vector2) -> void:
	var pixel := scene.get_global_transform_with_canvas() * projected
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = pixel
		event.pressed = down
		scene.call("_unhandled_input", event)
