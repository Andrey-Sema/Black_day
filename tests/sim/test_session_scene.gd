extends TestCase
## Exercise the actual map, fresh save, command HUD, collection and morning.
const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const PROFILE := "native_siege_preview18"
var scene: BattleSession


func _frames(n: int) -> void:
	for i in n:
		await tree.process_frame
		if is_instance_valid(scene) and DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")


func test_preview_load_order_and_automatic_dawn() -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_assault = true
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	await _check_scene()
	scene.queue_free()
	await frames(3)


func _check_scene() -> void:
	var hud := scene._hud
	hud.menu.hide()
	var story := scene._story
	story.open = true
	story.profile = StoryProfile.new()
	story.profile.name = PROFILE
	story.profile.completed = PackedStringArray([scene.db.story.start])
	story.dirty = true
	await _frames(2)
	hud.story._select("ridge_pass")
	hud.story._deploy.pressed.emit()
	await _frames(3)
	assert_true(scene.runner.live == null)
	scene.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _frames(3)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(scene.runner.live == null)
		return
	if scene.runner.live == null:
		fail("eligible assault did not start")
		return
	scene._save_battle()
	var path := BattleSave.story_path(PROFILE)
	if not scene._load_battle(path, true):
		fail("could not load tick zero")
		return
	await _frames(3)
	if scene.runner.live == null:
		fail("native owner unavailable after load")
		return
	var sim := scene.runner
	var w := scene.world
	var id := hud.engines.selected_engine()
	var wall := w.siege.fortress
	var point := BattleSpace.project(wall.center(wall.segments[wall.gate_index]), wall.height)
	hud.engines._aim.pressed.emit()
	for down: bool in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_RIGHT
		mouse.position = scene.get_global_transform_with_canvas() * point
		mouse.pressed = down
		scene.call("_unhandled_input", mouse)
	await _frames(3)
	assert_eq(scene.replay.commands.size(), 1)
	var origin := w.siege.get_machine(id).pos
	sim.start(20)
	sim.collect()
	await _frames(3)
	assert_eq(w.cpp_ticks, 20)
	assert_true(w.siege.get_machine(id).player_ordered)
	assert_true(origin != w.siege.get_machine(id).pos)
	scene._save_battle()
	var save := BattleSave.read(path)
	if save == null:
		fail("missing save")
		return
	assert_true(save.fast_forward(BattleSetup.from_replay(scene.db, save.replay)))
	# Leave the timer untouched. Collect a single long job to test the
	# final snapshot, full event history and the campaign's one-shot receipt.
	sim.start(w.siege.assault_end - w.tick)
	while not sim.is_ready():
		await tree.process_frame
	await _frames(5)
	assert_true(sim.live.stopped.is_empty(), sim.live.stopped)
	assert_empty(w.validate())
	assert_eq(sim.live.applied, w.siege.assault_end)
	assert_eq(scene._campaign.state.day, 2)
	assert_eq(scene._campaign.state.phase, CampaignState.Phase.MORNING)
	assert_true(scene.runner.live == null)
	assert_false(hud.campaign_panel._retry.visible)
