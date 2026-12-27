extends TestCase
## The battle music follows the battle: quiet before it, the combat loop (Act 1 has no enemy
## factions), a tense loop while the gate is about to fall, then a fanfare or a lament.


func test_music_follows_the_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var row := db.story.nodes["pale_bridge"]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = "pale_bridge"
	state.duration = 1
	state.challenge = 1
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.QUIET, "before the battle")
	world.step()
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.COMBAT, "the fight")
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	gate.hp = gate.max_hp / 4
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.TENSION, "the gate is about to fall")
	world.siege.winner = 0
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.VICTORY)
	world.siege.winner = 1
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.DEFEAT)


func test_battles_without_a_faction_keep_the_old_loop() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := BattleSetup.from_replay(db, BattleSetup.sandbox_replay(3, false))
	world.step()
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.COMBAT)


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


const Deck := preload("res://src/view/art/music_deck.gd")


## The title menu and the world map have a theme of their own; the pause menu keeps the battle's.
func test_the_title_menu_and_the_map_play_the_theme() -> void:
	assert_true(BattleHud.title_covers(false, true, GameMenu.Mode.MAIN))
	assert_true(BattleHud.title_covers(true, false, GameMenu.Mode.PAUSE), "the world map")
	assert_false(BattleHud.title_covers(false, true, GameMenu.Mode.PAUSE), "a paused battle")
	assert_false(BattleHud.title_covers(false, false, GameMenu.Mode.MAIN), "the battle itself")


func test_one_piece_gives_way_to_the_next() -> void:
	var deck := Deck.new()
	deck.current = BattleFeedback.QUIET
	deck._players[0].stream = BattleFeedback.QUIET
	deck._front = 0
	deck.turn_to(BattleFeedback.TITLE)
	assert_eq(deck.share, 0.0)
	deck.step(Deck.FADE * 0.5, -21.0)
	assert_near(deck._players[0].volume_db, -24.0, 0.1)
	assert_near(deck._players[1].volume_db, -24.0 + Deck.trim(BattleFeedback.TITLE), 0.1)
	deck.step(Deck.FADE, -21.0)
	assert_true(deck._players[0].stream == null, "the old piece is let go")
	assert_eq(deck._players[1].stream, BattleFeedback.TITLE)
	deck.silence()
	deck.free()


## The theme was mastered far quieter than the battle music.
func test_the_theme_is_as_loud_as_the_quiet_music() -> void:
	assert_true((BattleFeedback.TITLE as AudioStreamOggVorbis).loop)
	assert_true(Deck.trim(BattleFeedback.TITLE) > 6.0)
	assert_eq(Deck.trim(BattleFeedback.COMBAT), 0.0)
