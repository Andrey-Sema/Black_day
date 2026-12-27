extends "res://tests/sim/defense_scene_case.gd"


func _prepared(native: bool) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = native
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	LeanEnemy.old_numbers(scene.db)
	await _frames(3)
	var hud := scene._hud
	hud.options.native_battles = false  # The fixture selects the path via launch flags.
	hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = PROFILE
	scene._story.options.challenge = 0
	scene._story.options.oaths = 0
	scene._story.dirty = true
	await _frames(2)
	hud.story._select("raven_keep")
	hud.story._deploy.pressed.emit()
	await _frames(3)
	scene.ticker.paused = true
	for key: String in ["market", "smithy", "house", "tenement", "barracks", "infirmary"]:
		scene._campaign.receive("build", key)
		await _frames(2)
	for i in 2:
		scene._campaign.receive("smithy_crew", "1")
		await _frames(2)
	scene._campaign.receive("stock", "metal")
	await _frames(2)
	# The regular market stock pays for the town's metal. The work is
	# performed by exactly the same campaign queue as the construction UI.
	scene.call("_request_siege", A.BUILD_TOWER, 3, &"catapult", -1)
	await _frames(3)
	assert_true(scene._campaign.notice.is_empty())
	await _advance()


func _reopen_works() -> void:
	scene._save_battle()
	var save := BattleSave.read(BattleSave.story_path(PROFILE))
	assert_true(save != null)
	if save == null:
		return
	var reopened := BattleSetup.from_replay(scene.db, save.replay)
	var runner := SimRunner.new(reopened, false)
	assert_true(save.checksum.begins_with(BattleSave.Proof.DEFENSE_DOMAIN))
	assert_true(runner.begin_defense(scene._campaign.state, scene.runner.live.owner._generation))
	assert_true(
		runner.live.restore(
			reopened, save.tick, BattleWitness.taken_orders(save.replay), save.checksum
		)
	)
	assert_true(
		runner.live.owner.snapshot() == scene.runner.live.owner.snapshot(), "exact checkpoint"
	)
	assert_true(runner.live.enable_display(reopened))
	assert_true(runner.live.take_display(reopened).is_empty(), "no duplicate display notices")
