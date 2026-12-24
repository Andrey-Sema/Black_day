extends TestCase
## The test mode from the title menu to a battle and back (docs/TEST_MODE.md): the panel's
## orders reach the C++ battle and the player's own campaign stays as it was.

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var sandbox: Node


func test_the_menu_opens_a_chapter_fights_it_and_leaves_no_trace() -> void:
	if not NativeBridge.enabled:
		return
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	# The test mode needs the C++ battle whatever the player chose for his own campaigns.
	hud.options.native_battles = false
	tree.root.add_child(sandbox)
	await play(3)
	var flow: StoryFlow = sandbox.get("_story")
	var campaign: CampaignFlow = sandbox.get("_campaign")
	var own := flow.profile.name
	hud.menu.choose(&"trial")
	await play(3)
	assert_true(flow.trial and campaign.trial and hud.trial.visible)
	assert_eq(flow.profile.name, StoryFlow.TRIAL_PROFILE)
	hud.trial.scene_requested.emit("white_mill")
	await play_until(func() -> bool: return campaign.state.story_id == "white_mill")
	assert_eq(campaign.state.story_id, "white_mill", "the fourth chapter at once")
	assert_false(campaign.state.verified)
	var gold := campaign.state.gold
	hud.trial.campaign_requested.emit("trial_gold", 1234)
	await play_until(func() -> bool: return campaign.state.gold != gold)
	assert_eq(campaign.state.gold, gold + 1234)
	assert_false("[PAUSE]" in hud.status.text, "the preparations are never paused")
	var world: SimWorld = sandbox.get("world")
	var purse := world.commander.budget - world.commander.spent
	hud.trial.battle_requested.emit(TestCommand.Kind.ENEMY_GOLD, 5000, TestCommand.Front.EAST)
	await play(3)
	var plan: Label = hud.campaign_panel.get("_preview")
	assert_true(str(purse + 5000) in plan.text, "the gift shows at once: " + plan.text)
	hud.trial.battle_requested.emit(TestCommand.Kind.STRIKE, 9000, TestCommand.Front.NORTH)
	campaign.receive("advance", "")
	var ticker: Object = sandbox.get("ticker")
	await play_until(func() -> bool: return campaign.state.phase == CampaignState.Phase.ASSAULT, 60)
	ticker.set("paused", false)
	await play_until(func() -> bool: return _enemies() > 0, 300)
	assert_true(_enemies() > 0, "the column ordered in the morning marches")
	hud.trial.battle_requested.emit(TestCommand.Kind.WIN, 0, TestCommand.Front.EAST)
	await play_until(
		func() -> bool: return campaign.state.phase != CampaignState.Phase.ASSAULT, 600
	)
	assert_eq(campaign.state.phase, CampaignState.Phase.NIGHT, "won: " + _standing())
	hud.menu.choose(&"main")
	await play(3)
	assert_false(flow.trial or campaign.trial or hud.trial.visible)
	assert_eq(flow.profile.name, own, "the player's profile is back")
	assert_eq(flow.options.story_profile, own)
	sandbox.queue_free()
	await frames(3)


func _enemies() -> int:
	var world: SimWorld = sandbox.get("world")
	return world.units.filter(func(u: SimUnit) -> bool: return u.team == 1).size()


## What the battle says of itself when the ordered victory does not come.
func _standing() -> String:
	var world: SimWorld = sandbox.get("world")
	var runner: SimRunner = sandbox.get("runner")
	var ticker: Object = sandbox.get("ticker")
	var hud: BattleHud = sandbox.get("_hud")
	var notice: Label = hud.trial.get("_notice")
	var waiting: Array = sandbox.get("_pending_trials")
	return (
		"tick %d, winner %d, failed %s, paused %s, menu %s, waiting %d + %d, enemies %d, '%s', '%s'"
		% [
			world.tick,
			world.get_winner(),
			world.cpp_failed,
			ticker.get("paused"),
			hud.menu.visible,
			waiting.size(),
			world._pending.size(),
			_enemies(),
			notice.text,
			"no owner" if runner.live == null else runner.live.stopped,
		]
	)


func play(count: int) -> void:
	for i in count:
		await tree.process_frame
		if is_instance_valid(sandbox):
			sandbox.call("_on_frame_pre_draw")


## The world is read only between the background ticks: a look while the worker writes it
## crashed one run on Windows and lost an order in another.
func play_until(done: Callable, limit: int = 120) -> void:
	for i in limit:
		var runner: SimRunner = sandbox.get("runner")
		while not runner.is_ready():
			await play(1)
			runner = sandbox.get("runner")
		if done.call():
			return
		await play(1)
