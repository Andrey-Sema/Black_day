extends TestCase
## A hire or a building in the campaign's morning rebuilds the battle scene: the camera stays
## where the player left it and the window keeps its mode (a player's report, 0.18.0).

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var sandbox: Node


func test_a_hire_keeps_the_camera_where_the_player_left_it() -> void:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	hud.menu.visible = false
	(sandbox.get("_story") as StoryFlow).open = false
	sandbox.set("scenario", 0)
	sandbox.call("_new_battle")
	await play(3)
	var camera: BattleCamera = sandbox.get("_camera")
	var gate_view := camera.position
	camera.zoom = Vector2.ONE * 0.8
	camera.center_on(camera.position + Vector2(-300.0, 120.0))
	var spot := camera.position
	var campaign: CampaignFlow = sandbox.get("_campaign")
	var before := campaign.state.roster.size()
	campaign.receive("hire", "militia")
	await play_until(func() -> bool: return campaign.state.roster.size() > before)
	await play(3)
	assert_eq(campaign.state.roster.size(), before + 1, "the squad was hired")
	assert_near(camera.zoom.x, 0.8, 0.001, "the zoom stayed")
	# The headless mouse sits in a corner, so edge scrolling drifts the view a little.
	assert_true(camera.position.distance_to(spot) < 120.0, "the camera did not jump")
	assert_true(camera.position.distance_to(gate_view) > 200.0, "not back at the gate")
	sandbox.queue_free()
	await play(2)


func test_windowed_by_choice_but_borderless_full_screen_by_default() -> void:
	var options := GameOptions.new()
	assert_eq(options.window_mode, GameOptions.WindowMode.BORDERLESS)
	options.apply({})
	assert_eq(options.window_mode, GameOptions.WindowMode.BORDERLESS, "no saved choice")
	assert_true(options.confine_cursor, "the cursor stays in the window by default")
	options.apply({"window_mode": 0, "confine_cursor": false})
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_eq(copy.window_mode, GameOptions.WindowMode.WINDOWED)
	assert_false(copy.confine_cursor)


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


func play_until(done: Callable, limit: int = 120) -> void:
	for i in limit:
		if done.call():
			return
		await play(1)
