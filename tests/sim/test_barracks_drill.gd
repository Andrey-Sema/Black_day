extends TestCase


func test_barracks_prioritise_class_then_tier_then_roster_id() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var roster: Array[Dictionary] = [
		row("archer", 17),
		row("rondashier", 7),
		row("scout_rider", 5),
		row("militia", 8),
		row("archer", 4),
		row("militia", 12),
		row("swordsman", 11),
		row("militia", 3),
		row("captain", 1),
		row("militia", 2, 0),
	]
	assert_eq(BarracksDrill.select_squads(db, roster), PackedInt32Array([3, 8, 12, 11, 7, 5]))
	roster.reverse()
	assert_eq(BarracksDrill.select_squads(db, roster), PackedInt32Array([3, 8, 12, 11, 7, 5]))
	roster.pop_front()
	roster.pop_front()
	assert_eq(BarracksDrill.select_squads(db, roster).size(), 6)
	roster = [row("archer", 20), row("crossbowman", 3), row("scout_rider", 17)]
	assert_eq(BarracksDrill.select_squads(db, roster), PackedInt32Array([17, 20, 3]))


func test_the_new_replay_applies_one_barracks_drill_and_old_replays_do_not() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := CampaignState.start(db, 81, 0, 0)
	assert_eq(state.build(db, "barracks"), "")
	assert_eq(state.build(db, "barracks"), "")
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var ids := BarracksDrill.select_squads(db, state.roster)
	for roster_id: int in world.supplies.deployment:
		var squad := world.get_squad(world.supplies.deployment[roster_id])
		if roster_id in ids:
			assert_eq(squad.drill.flat_damage, 2)
			assert_eq(squad.drill.armor, 2)
		else:
			assert_true(squad.drill == null or squad.drill.flat_damage == 0)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase("barracks_drill")
	var legacy := BattleSetup.from_replay(db, replay)
	for roster_id: int in legacy.supplies.deployment:
		var squad := legacy.get_squad(legacy.supplies.deployment[roster_id])
		assert_true(squad.drill == null or squad.drill.flat_damage == 0)


static func row(kind: String, id: int, fit: int = 1) -> Dictionary:
	return {"kind": kind, "id": id, "fit": fit}
