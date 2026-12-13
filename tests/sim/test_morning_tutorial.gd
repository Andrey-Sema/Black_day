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
	# The tutorial must advance after opening the automatic cannon, which has no turn buttons.
	hud.guide.step = _step_of("aimed")
	await play(2)
	assert_true(hud.guide.visible, "aiming is taught in the morning")
	assert_true(hud.guide.target.x >= 0.0, "the arrow shows the cannon")
	var aim_world: SimWorld = sandbox.get("world")
	var cannon := GuidePointer.sector_tower(aim_world)
	assert_true(cannon != null and cannon.automatic_gun(aim_world.siege))
	var foot := MarchFortress.tower_foot(aim_world.siege, cannon.site)
	var pick := TowerArt.tower_body(foot, cannon, TowerArt.module_width(aim_world.siege, cannon))
	assert_true(hud.tower_popup.try_open(aim_world, pick.get_center(), 1.0))
	await play(3)
	assert_false(hud.tower_popup._aim_row.visible)
	assert_eq(hud.guide.waiting_for(), "tab", "inspecting the tower completes the step")
	assert_eq(hud.guide.wanted(), &"traps")
	# Formations are taught in the morning too (0.18.0): a formation order completes the step.
	hud.guide.step = _step_of("formation")
	await play(2)
	assert_true(hud.guide.visible, "formations are shown before the assault")
	hud.action_requested.emit(&"formation_square")
	await play(3)
	assert_eq(hud.guide.waiting_for(), "commands", "a formation order completes the step")
	hud.guide.step = _step_of("orders")  # the battle's first step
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


static func _step_of(fact: String) -> int:
	for index in Tutorial.STEPS.size():
		if str(Tutorial.STEPS[index]["fact"]) == fact:
			return index
	return -1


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


func test_the_wall_popup_demolishes_a_tower_in_the_morning() -> void:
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
	var campaign: CampaignFlow = sandbox.get("_campaign")
	var world: SimWorld = sandbox.get("world")
	var tower: SiegeTower = world.siege.towers.values()[0]
	var count := world.siege.towers.size()
	hud.wall_popup.open(tower.section, Vector2(400, 300), Vector2(1600, 900), tower.site)
	await play(2)
	var button: Button = hud.wall_popup.get("_demolish")
	assert_true(button.visible, "a tower between battles can be demolished")
	assert_true(button.text.contains("+"), "the button says how much comes back")
	var before := campaign.state.gold
	button.pressed.emit()
	await play_until(func() -> bool: return campaign.state.gold > before)
	await play(2)
	world = sandbox.get("world")
	assert_true(campaign.state.gold > before, "gold came back")
	assert_eq(world.siege.towers.size(), count - 1, "the tower is gone")
	sandbox.queue_free()
	await play(2)
