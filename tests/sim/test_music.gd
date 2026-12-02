extends TestCase
## The battle music follows the battle: quiet before it, the enemy faction's theme, a tense
## loop while the gate is about to fall, then a fanfare or a lament.


func test_music_follows_the_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var row := db.story.nodes["pale_bastion"]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = "pale_bastion"
	state.duration = 1
	state.challenge = 1
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.QUIET, "before the battle")
	world.step()
	assert_eq(BattleFeedback.pick_music(world), BattleFeedback.THEMES["undead"], "the undead")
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
	assert_eq(BattleFeedback.sound_of_blow(blow), "clash", "steel on steel")
	blow.ranged = true
	assert_eq(BattleFeedback.sound_of_blow(blow), "arrow_hit", "an arrow striking")
	blow.critical = true
	assert_eq(BattleFeedback.sound_of_blow(blow), "heavy_hit", "a critical hit crashes")
	blow.type = SimEvent.Type.BRACED
	assert_eq(BattleFeedback.sound_of_blow(blow), "splinter", "pikes break the charge")
	var shot := SiegeShot.new(SiegeShot.Target.AREA, 1, Vector2.ZERO, Vector2(300, 0), 0, 20, 10)
	assert_eq(BattleFeedback.sound_of_launch(shot), "bow", "a ballista twangs")
	shot.lob = true
	assert_eq(BattleFeedback.sound_of_launch(shot), "catapult")
	shot.bounces = true
	assert_eq(BattleFeedback.sound_of_launch(shot), "cannon")
	for sound: String in BattleFeedback.LOUDNESS:
		var takes := BattleFeedback.bank(sound)
		assert_false(takes.is_empty(), sound)
		assert_true(
			sound == "alarm" or takes != BattleFeedback.ALARM, "%s has its own bank" % sound
		)
		for take in takes:
			assert_true(take != null and take.get_length() > 0.05, "%s: a real take" % sound)


func test_every_sound_file_names_its_source_and_license() -> void:
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.md")
	for file in DirAccess.get_files_at("res://assets/audio"):
		if file.get_extension() in ["ogg", "wav"]:
			assert_true(credits.contains("`assets/audio/%s`" % file), file + " in CREDITS.md")
