extends "res://tests/sim/defense_scene_case.gd"
## The Options toggle "Battles on the C++ core" starts an admitted campaign defense on the
## C++ owner without the launch flags, as the flags do; off, the battle stays on GDScript.


func _open_with_option(enabled: bool) -> void:
	scene = (load(SCENE) as PackedScene).instantiate() as BattleSession
	scene.experimental_defense = false
	scene.experimental_assault = false
	scene._hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _frames(3)
	var hud := scene._hud
	hud.menu.hide()
	hud.options.native_battles = enabled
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
	await _advance()


func _close() -> void:
	scene._hud.options.native_battles = false
	scene.queue_free()
	await frames(3)


func test_option_starts_the_defense_on_cpp() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _open_with_option(true)
	assert_true(
		scene.runner != null and scene.runner.live != null, "the option did not ask for C++"
	)
	if scene.runner.live != null:
		assert_false(scene.world.cpp_failed)
		assert_true(scene.runner.live.stopped.is_empty())
	assert_true(DataConvert.to_bool(scene.world.get_meta(&"native_requested", false)))
	await _close()


func test_option_off_keeps_gdscript() -> void:
	await _open_with_option(false)
	assert_true(scene.runner != null and scene.runner.live == null)
	assert_false(DataConvert.to_bool(scene.world.get_meta(&"native_requested", true)))
	await _close()


func test_option_survives_the_options_file() -> void:
	var options := GameOptions.new()
	options.native_battles = true
	var copy := GameOptions.new()
	copy.apply(options.snapshot())
	assert_true(copy.native_battles)
	assert_false(GameOptions.new().native_battles, "off by default until Act I is 12/12")
