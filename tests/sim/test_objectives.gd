extends TestCase
## Story objectives that end a battle early: a poisoned well loses it, a slain commander
## wins it.


func _story_world(db: GameDB, id: String) -> SimWorld:
	var row := db.story.nodes[id]
	var state := CampaignState.start(db, DataConvert.to_int(row["seed"]), 1, 0)
	state.story_id = id
	state.duration = DataConvert.to_int(row["days"])
	state.challenge = 1
	assert_true(CampaignBattle.begin(state, false), id)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func test_enemies_at_the_well_poison_it_and_lose_the_battle() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := _story_world(db, "pale_bastion")
	assert_eq(world.front.objective, "well")
	var well := world.front.well_point(world)
	var kind := StringName(str(world.front.faction["line"]))
	world.spawn_squad(kind, 1, well, Vector2.LEFT)
	for i in 4:
		world.step()
	assert_true(world.front.well_taint > 0, "enemy soldiers at the well poison it")
	world.front.well_taint = db.rules.front.well_poison_ticks - 3  # nearly poisoned
	for i in 10:
		world.step()
		if world.siege.winner != SimWorld.NO_WINNER:
			break
	assert_true(world.front.well_lost, "the well is lost")
	assert_eq(world.siege.winner, 1, "a poisoned well loses the battle at once")
	assert_false(world.front.objective_met(world))


func test_a_clean_well_recovers() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := _story_world(db, "pale_bastion")
	world.front.well_taint = 50
	world.step()
	assert_eq(world.front.well_taint, 50 - db.rules.front.well_recover)


func test_slaying_the_commander_wins_at_once() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var world := _story_world(db, "hushed_gates")
	assert_eq(world.front.objective, "commander")
	assert_true(world.front.boss, "the commander takes the field")
	for i in 1200:
		world.step()
		if world.front.boss_squad > 0 or world.front.boss_engine >= 0:
			break
	assert_true(world.front.boss_squad > 0 or world.front.boss_engine >= 0, "he arrived")
	assert_eq(world.siege.winner, SimWorld.NO_WINNER)
	var boss := world.get_squad(world.front.boss_squad)
	if boss != null:
		for unit in boss.members:
			Combat.apply_damage(world, unit, 100000, unit.pos)
	else:
		world.siege.get_machine(world.front.boss_engine).damage(100000)
	for i in 3:
		world.step()
	assert_eq(world.siege.winner, 0, "his army flees when he falls")
