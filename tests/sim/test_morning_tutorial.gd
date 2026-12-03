extends TestCase
## The tutorial starts on the campaign's first morning, before the enemy comes, and the hint
## about the hero points at the hero (a player's report, 0.18.0: the tutorial only began with
## the fighting, and "Your hero" circled an ordinary squad).

const SCENE: String = "res://scenes/sandbox/battle_sandbox.tscn"

var sandbox: Node


func test_the_tutorial_teaches_the_morning_before_the_assault() -> void:
	sandbox = (load(SCENE) as PackedScene).instantiate()
	var hud: BattleHud = sandbox.get("_hud")
	hud.menu.allow_quit = false
	tree.root.add_child(sandbox)
	await play(3)
	hud.menu.visible = false
	(sandbox.get("_story") as StoryFlow).open = false
	sandbox.set("scenario", 0)
	sandbox.call("_new_battle")
	hud.guide.restart()
	await play(3)
	var campaign: CampaignFlow = sandbox.get("_campaign")
	assert_eq(campaign.state.phase, CampaignState.Phase.MORNING)
	assert_true(hud.guide.visible, "the tutorial is on screen in the morning")
	assert_eq(hud.guide.waiting_for(), "hired", "it begins with hiring")
	assert_true(hud.guide.target.x >= 0.0, "its arrow shows where to hire")
	hud.campaign_panel.requested.emit("hire", "militia")
	await play(3)
	assert_eq(hud.guide.waiting_for(), "tab", "a hire completes the step")
	assert_eq(hud.guide.wanted(), &"towers")
	hud.guide.step = Tutorial.STEPS.size() - 4  # the battle's first step
	await play(2)
	assert_false(hud.guide.visible, "battle steps wait for the battle")
	# The hint about the hero points at the hero, not at the first squad of the army.
	var world: SimWorld = sandbox.get("world")
	var hero := FirstSight.subject(world, "champion") as SimUnit
	assert_true(hero != null and hero.def.champion and hero.team == 0, "the hint's subject")
	hud.first_sight.current = "champion"
	hud.first_sight.visible = true
	var drawn: Dictionary[int, Vector2] = (sandbox.get("_soldiers") as Object).get("drawn")
	var canvas := sandbox.get_viewport().get_canvas_transform()
	var point := GuidePointer.new(world, drawn, canvas).hint(hud.first_sight.current)
	assert_true(drawn.has(hero.id), "the hero is drawn")
	assert_true(
		point.distance_to(canvas * (drawn[hero.id] + Vector2(0.0, -24.0))) < 1.0,
		"the arrow points at the hero"
	)
	hud.first_sight.current = ""
	hud.first_sight.visible = false
	sandbox.queue_free()
	await play(2)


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
