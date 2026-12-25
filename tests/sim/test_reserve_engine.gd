extends TestCase
## When the C++ owner refuses a battle or stops in it, the battle goes on with the script
## simulation: visibly, with a report, and to an end the campaign accepts
## (docs/CORE_STABILITY.md, the safety net).

const Strict = preload("res://tests/sim/test_require_native.gd")


class Session:
	extends Strict.QuietSession
	var reports: int = 0

	func _report_reserve() -> void:
		reports += 1


func _morning() -> Session:
	var scene := Session.new()
	for part: Node in [scene._hud, scene._soldiers, scene._feedback, scene._hover]:
		scene.add_child(part)
	tree.root.add_child(scene)
	scene._hud.build(InputConfig.new())
	scene.db = GameDB.load_default(SimWorld.TICK_RATE)
	scene.scenario = 0
	scene.require_native = false
	scene._hud.options.native_battles = true
	var state := StoryProfile.new().prepare(scene.db, "raven_keep")
	assert_true(CampaignBattle.begin(state, false))
	scene._campaign.state = state
	scene.replay = CampaignBattle.scenario(state, scene.db)
	scene.world = BattleSetup.from_replay(scene.db, scene.replay)
	scene._story.open = false
	scene._hud.menu.hide()
	scene.ticker.paused = false
	return scene


func _run(scene: Session, ticks: int) -> void:
	scene.runner.start(ticks)
	scene.runner.collect()


func test_a_stopped_owner_hands_the_battle_over_in_the_middle() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var scene := _morning()
	scene.runner = scene._make_runner()
	assert_true(scene.runner.live != null, str(scene.world.get_meta(&"native_refusal", "")))
	_run(scene, 400)
	scene.runner.live._halt(scene.world, "a test stop")
	scene._review_battle()
	assert_true(scene.runner.live == null, "no owner")
	assert_false(scene.ticker.paused, "the player notices no pause")
	assert_eq(scene._native_error, "", "nothing holds the ticks")
	assert_true(scene._native_error_label.visible, "but the mark stays on the screen")
	assert_true(
		SimRoute.owner_label(scene.world).begins_with("Battle: GDScript ("),
		SimRoute.owner_label(scene.world)
	)
	_run(scene, 100)
	scene._review_battle()
	scene._review_battle()
	assert_eq(scene.reports, 1, "one report a battle")
	assert_eq(scene.world.tick, 500)
	assert_empty(scene.world.validate())
	var ids := PackedInt32Array([scene.world.squads[0].id])
	var to := scene.world.squads[0].anchor + Vector2(40, 0)
	assert_true(scene._submit_order(MoveCommand.create(501, ids, to)), "orders are still heard")
	_run(scene, 20)
	assert_empty(scene.world.validate())
	scene.free()


func test_the_campaign_goes_on_after_such_a_battle() -> void:
	var scene := _morning()
	var state := scene._campaign.state
	var was_enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	scene.runner = scene._make_runner()
	NativeBridge.enabled = was_enabled
	assert_true(scene.runner.live == null, "no owner")
	assert_true(scene._native_error_label.visible)
	_run(scene, 20)
	assert_eq(scene.world.tick, 20)
	scene.world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, scene.world), "the day ends")
	assert_eq(state.phase, CampaignState.Phase.NIGHT)
	scene.free()
