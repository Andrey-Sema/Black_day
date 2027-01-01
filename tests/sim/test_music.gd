extends TestCase
## What the battle sounds like: the scene the music follows, the banks of real recordings and
## who hears them. The player and its lists are tested in test_jukebox.gd.


func test_music_follows_the_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var row := db.story.nodes["pale_bridge"]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = "pale_bridge"
	state.duration = 1
	state.challenge = 1
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(BattleFeedback.scene_of(world), &"calm", "before the battle")
	world.step()
	assert_eq(BattleFeedback.scene_of(world), &"siege", "siege starts on the first tick")
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	gate.hp = gate.max_hp / 4
	assert_eq(BattleFeedback.scene_of(world), &"alarm", "the gate is about to fall")
	var battle := ScriptedBattle.new()
	world.siege.scripted = battle
	assert_eq(BattleFeedback.scene_of(world), &"alarm")
	battle.open = true
	assert_eq(BattleFeedback.scene_of(world), &"evacuation")
	world.siege.winner = 0
	battle.outcome = ScriptedBattle.Outcome.AWAY
	assert_eq(BattleFeedback.scene_of(world), &"retreat")
	battle.outcome = ScriptedBattle.Outcome.HELD
	assert_eq(BattleFeedback.scene_of(world), &"victory")
	world.siege.winner = 1
	assert_eq(BattleFeedback.scene_of(world), &"defeat")


func test_every_blow_and_launch_has_a_sound_bank() -> void:
	var blow := SimEvent.new()
	blow.type = SimEvent.Type.HIT
	assert_eq(BattleSounds.sound_of_blow(blow), "clash", "steel on steel")
	blow.ranged = true
	assert_eq(BattleSounds.sound_of_blow(blow), "arrow_hit", "an arrow striking")
	blow.critical = true
	assert_eq(BattleSounds.sound_of_blow(blow), "heavy_hit", "a critical hit crashes")
	blow.type = SimEvent.Type.BRACED
	assert_eq(BattleSounds.sound_of_blow(blow), "splinter", "pikes break the charge")
	var shot := SiegeShot.new(SiegeShot.Target.AREA, 1, Vector2.ZERO, Vector2(300, 0), 0, 20, 10)
	assert_eq(BattleSounds.sound_of_launch(shot), "bow", "a ballista twangs")
	shot.lob = true
	assert_eq(BattleSounds.sound_of_launch(shot), "catapult")
	shot.bounces = true
	assert_eq(BattleSounds.sound_of_launch(shot), "cannon")
	for sound: String in BattleSounds.LOUDNESS:
		var takes := BattleSounds.bank(sound)
		assert_false(takes.is_empty(), sound)
		assert_true(sound == "alarm" or takes != BattleSounds.ALARM, "%s has its own bank" % sound)
		for take in takes:
			assert_true(take != null and take.get_length() > 0.05, "%s: a real take" % sound)


## A sword that rings the same every time was the players' complaint: takes of a bank differ.
func test_a_bank_does_not_repeat_one_take() -> void:
	assert_true(BattleSounds.CLASH.size() >= 12, "enough swords for a melee")
	for sound: String in BattleSounds.LOUDNESS:
		var takes := BattleSounds.bank(sound)
		assert_true(sound == "alarm" or takes.size() > 1, "%s has variations" % sound)
		for i in takes.size():
			assert_eq(takes.find(takes[i]), i, "%s: take %d is its own" % [sound, i])


func test_an_order_is_answered_by_its_own_sound() -> void:
	assert_eq(OrderVoice.sounds_of(OrderVoice.Kind.MOVE), OrderVoice.STEPS)
	assert_eq(OrderVoice.sounds_of(OrderVoice.Kind.ATTACK), OrderVoice.BLADES)
	assert_eq(OrderVoice.sounds_of(OrderVoice.Kind.HOLD), OrderVoice.SHIELDS)


func test_every_sound_file_names_its_source_and_license() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	for file in DirAccess.get_files_at("res://assets/audio"):
		if file.get_extension() in ["ogg", "wav"]:
			assert_true(credits.contains("`assets/audio/%s`" % file), file + " in CREDITS.md")


func test_single_soldiers_are_heard_only_zoomed_in_on_them() -> void:
	var view := Rect2(-400, -300, 800, 600)
	var near := 2.2
	var battle_view := 1.05
	assert_eq(BattleSounds.level("clash", battle_view), 0.0, "no blows at the battle view")
	assert_false(BattleSounds.heard("death", Vector2.ZERO, view, battle_view))
	assert_true(BattleSounds.heard("clash", Vector2.ZERO, view, near), "zoomed in: heard")
	assert_false(BattleSounds.heard("clash", Vector2(900, 0), view, near), "off the screen")
	assert_true(BattleSounds.heard("cannon", Vector2.ZERO, view, BattleCamera.MIN_ZOOM))
	assert_true(BattleSounds.heard("impact", Vector2(700, 0), view, near), "a blast nearby")
	assert_true(
		BattleSounds.level("cannon", BattleCamera.MIN_ZOOM) < BattleSounds.level("cannon", 1.0),
		"engines are quieter from afar"
	)
	assert_true(
		BattleSounds.din_volume(1.0, battle_view) > BattleSounds.din_volume(1.0, near) + 6.0,
		"the din of the fighting is heard from afar, single blows up close"
	)
	assert_true(BattleSounds.din_volume(0.0, battle_view) < -60.0, "no fighting, no din")


## The title menu and the world map have a theme of their own; the pause menu keeps the battle's.
func test_the_title_menu_and_the_map_play_the_theme() -> void:
	assert_true(BattleHud.title_covers(false, true, GameMenu.Mode.MAIN))
	assert_true(BattleHud.title_covers(true, false, GameMenu.Mode.PAUSE), "the world map")
	assert_false(BattleHud.title_covers(false, true, GameMenu.Mode.PAUSE), "a paused battle")
	assert_false(BattleHud.title_covers(false, false, GameMenu.Mode.MAIN), "the battle itself")


## Headless: seed every player with a stream without starting the dummy audio driver. Covering
## the battle must release them and the pending talk/caption, not just choose title music.
func test_covering_the_battle_releases_its_old_sounds() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var feedback := BattleFeedback.new()
	tree.root.add_child(feedback)
	var voice := AudioStreamPlayer2D.new()
	feedback.add_child(voice)
	feedback._voices.append(voice)
	feedback._wind.stream = BattleFeedback.WIND
	feedback._din.stream = BattleSounds.DIN
	voice.stream = BattleSounds.CANNON[0]
	feedback._heat = 1.0
	feedback._duck = 1.0
	feedback.subtitle = "Artillery impact"
	feedback._talk_queue.append(SimEvent.new())
	feedback.talk.babble.zoom = BattleSounds.NEAR_FULL
	assert_true(
		feedback.talk.babble.say(
			1, db.voices.voice_for(&""), "Moving!", BattleTalk.Style.ORDER, 4, Vector2.ZERO, 3.0
		)
	)
	feedback.title = true
	assert_true(feedback._wind.stream == null, "wind is released")
	assert_true(feedback._din.stream == null, "the din is released")
	assert_true(voice.stream == null, "effects are released")
	assert_false(feedback.talk.babble.speaking(1), "chatter is stopped")
	assert_true(feedback._talk_queue.is_empty(), "no late line")
	assert_eq(feedback.subtitle, "", "no stale caption")
	assert_eq(feedback._heat, 0.0)
	assert_eq(feedback._duck, 0.0)
	feedback.queue_free()
	await frames(1)


func test_late_events_are_not_played_under_the_map_or_after_resume() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var feedback := BattleFeedback.new()
	var camera := BattleCamera.new()
	var art := SoldierArt.new()
	feedback.soldiers = art
	tree.root.add_child(camera)
	tree.root.add_child(art)
	tree.root.add_child(feedback)
	var world := BattleSetup.open_field(db, 37, {&"archer": 1}, {&"swordsman": 1})
	var ticker := FixedTicker.new(SimWorld.TICK_RATE)
	var selection := Selection.new(0)
	var messages: Array[SimEvent] = [SimEvent.new()]
	messages[0].type = SimEvent.Type.IMPACT
	feedback.title = true
	feedback.events(messages, camera)
	assert_true(feedback._talk_queue.is_empty(), "don't queue events behind the map")
	assert_eq(feedback.subtitle, "")
	feedback.update(world, selection, ticker, camera, 0.016)
	assert_eq(feedback._launch_tick, world.tick, "skip already visible launches")
	feedback.hold(1.0, ticker, camera, 0.016)
	assert_true(feedback._wind.stream == null and feedback._din.stream == null)
	assert_eq(feedback.soundtrack(world), &"menu")
	feedback.cover_music = &"retreat"
	assert_eq(feedback.soundtrack(world), &"retreat")
	feedback.title = false
	feedback.events(messages, camera)
	assert_eq(feedback._talk_queue.size(), 1, "fresh battle events are accepted again")
	world.step()
	feedback.update(world, selection, ticker, camera, 0.016)
	assert_eq(feedback.soundtrack(world), &"siege")
	assert_true(feedback._talk_queue.is_empty())
	feedback.queue_free()
	camera.queue_free()
	art.queue_free()
	await frames(1)


func test_covering_silences_an_order_and_does_not_replay_it() -> void:
	var voice := OrderVoice.new()
	tree.root.add_child(voice)
	var move := MoveCommand.create(1, PackedInt32Array([1]), Vector2(10, 20))
	voice.acknowledge(move)
	assert_eq(voice.bubbles.size(), 1)
	voice._call.stream = OrderVoice.STEPS[0]
	voice.covered = true
	assert_true(voice._call.stream == null)
	assert_true(voice.bubbles.is_empty())
	voice.acknowledge(move)
	assert_true(voice.bubbles.is_empty(), "late acknowledgements behind the map are suppressed")
	voice.covered = false
	voice.acknowledge(move)
	assert_eq(voice.bubbles.size(), 1, "fresh orders are heard immediately on return")
	voice.queue_free()
	await frames(1)


class HeldRunner:
	extends SimRunner

	func is_ready() -> bool:
		return false


## The actual sandbox frame loop must switch presentation without waiting for the worker.
## The nonblocking reserve notice is hidden only while the battle is covered, not erased.
func test_title_transition_while_the_simulation_holds_a_frame() -> void:
	var packed := load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene
	var scene := packed.instantiate() as BattleSession
	tree.root.add_child(scene)
	scene.set_process(false)
	scene.runner.join()
	scene._hud.menu.choose(&"commander")
	scene._story.open = false
	scene._hud.story.hide()
	scene._hud.menu.hide()
	scene.call("_process", 0.0)
	var original := scene.runner
	original.join()
	scene.runner = HeldRunner.new(scene.world, false)
	scene._mark_native(BattleSession.RESERVE_NOTICE, Color.YELLOW)
	assert_true(scene._native_error_label.visible)
	var voice: OrderVoice = scene.get("_voice")
	scene._hud.menu.open(GameMenu.Mode.PAUSE)
	scene.call("_process", 0.0)
	assert_false(scene._feedback.title, "tactical pause preserves the battlefield soundscape")
	assert_false(voice.covered)
	assert_true(scene._native_error_label.visible)
	scene._hud.menu.open(GameMenu.Mode.MAIN)
	scene.call("_process", 0.0)
	assert_true(scene._feedback.title, "even an unfinished job must respect the title")
	assert_true(voice.covered)
	assert_eq(scene.runner.held_frames, 2)
	assert_false(scene._native_error_label.visible, "no reserve banner over the title")
	scene.runner = original
	scene._hud.menu.hide()
	scene.call("_process", 0.0)
	assert_false(scene._feedback.title)
	assert_false(voice.covered)
	assert_true(scene._native_error_label.visible, "the current battle still uses the reserve")
	scene._story.open = true
	scene.call("_process", 0.0)
	assert_true(scene._feedback.title, "the safe frame opens the campaign map")
	assert_true(voice.covered)
	assert_false(scene._native_error_label.visible, "no reserve banner over the map")
	scene._native_error = "test refusal"
	scene._mark_native("test refusal", Color.RED)
	assert_true(scene._native_error_label.visible, "a blocking error is not hidden")
	scene._clear_native_error()
	scene._story.open = false
	scene.call("_process", 0.0)
	assert_false(
		scene._native_error_label.visible, "a rebuilt battle must not resurrect an old notice"
	)
	scene.queue_free()
	await frames(2)
