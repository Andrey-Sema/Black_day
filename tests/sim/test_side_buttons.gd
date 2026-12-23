extends TestCase
## The side buttons over the minimap (SideButtons): whom they pick and how the scene obeys them.
const Lean = preload("res://tests/sim/lean_enemy.gd")
const Mornings = preload("res://tests/sim/test_session_defense_day2.gd")


## The second morning of [param scene], ready to be fought.
func _second_day(scene: String) -> StoryProfile:
	var mornings := Mornings.new()
	var story: StoryProfile = mornings._second_morning(Lean.load_db(), scene)
	assert_true(story != null)
	StoryBot.prepare(GameDB.load_default(SimWorld.TICK_RATE), story.battle)
	return story


func _world(story: StoryProfile) -> SimWorld:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(story.battle, db))


func test_a_side_button_picks_the_guards_of_that_wall() -> void:
	var story := _second_day("cinder_yard")
	var world := _world(story)
	var wall := world.siege.fortress
	var own: Array[SimSquad] = []
	for squad in world.squads:
		if squad.team == 0 and Selection.can_pick(squad) and squad.wall_section < 0:
			own.append(squad)
	assert_true(own.size() >= 3)
	var heart := wall.ring.yard.get_center()
	for squad in own:
		squad.anchor = heart
	for squad in world.squads:
		if squad.team == 0 and squad.wall_section >= 0:
			assert_eq(
				SideButtons.guarded(wall, squad), CastleSides.of_section(wall, squad.wall_section)
			)
	var north := CastleSides.middle(wall, CastleSides.NORTH)
	own[0].anchor = north + Vector2(0, 200)
	own[1].anchor = north + Vector2(0, -200)
	var picked := SideButtons.squads_of(world, CastleSides.NORTH)
	assert_true(own[0].id in picked, "in the yard behind the wall")
	assert_true(own[1].id in picked, "on a sally before it")
	assert_false(own[2].id in picked, "the reserve stays")
	own[0].anchor = heart
	own[1].anchor = heart + Vector2(0, -20)
	for squad in world.squads:
		if CastleSides.of_section(wall, squad.wall_section) == CastleSides.NORTH:
			squad.wall_section = -1
			squad.anchor = heart
	picked = SideButtons.squads_of(world, CastleSides.NORTH)
	assert_eq(picked[0], own[1].id, "an empty wall calls the nearest reserve")
	assert_true(picked.size() <= SideButtons.RESERVE)


## The button only asks; the scene picks the squads and moves the camera on its next frame.
func test_the_side_button_works_through_the_scene() -> void:
	var scene: PackedScene = load("res://scenes/sandbox/battle_sandbox.tscn")
	var battle := scene.instantiate() as BattleSession
	tree.root.add_child(battle)
	await frames(2)
	var story := _second_day("cinder_yard")
	battle._story.profile = story
	battle._story.request("deploy", "cinder_yard")
	battle._hud.menu.hide()
	await frames(4)
	battle._story.open = false
	await frames(4)
	var buttons := battle.find_children("*", "SideButtons", true, false)[0] as SideButtons
	assert_true(buttons.is_visible_in_tree())
	assert_eq(battle.world.siege.fortress.west_field, true)
	battle.selection.clear()
	var east := buttons._buttons[CastleSides.EAST]
	east.pressed.emit()
	assert_true(battle.selection.is_empty(), "nothing before the runner is collected")
	await frames(3)
	var guards := SideButtons.squads_of(battle.world, CastleSides.EAST)
	assert_true(guards.size() > 1)
	assert_eq(battle.selection.ids(), guards)
	var wall := CastleSides.middle(battle.world.siege.fortress, CastleSides.EAST)
	assert_true(battle._camera.position.distance_to(BattleSpace.project(wall)) < 5.0)
	var west := SideButtons.squads_of(battle.world, CastleSides.WEST)
	battle._hud.touch.mode = TouchBar.Mode.SELECT
	battle._hud.mobile_controls = true
	battle._request_action(&"side_west")
	await frames(3)
	assert_eq(battle.selection.ids().size(), guards.size() + west.size(), "touch adds")
	battle._hud.mobile_controls = false
	battle.queue_free()
	await frames(2)
