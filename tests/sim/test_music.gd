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
