extends TestCase


func test_manual_posts_face_their_own_front_in_simulation_and_sprite() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := _posted_replay(db)
	var world := BattleSetup.from_replay(db, replay)
	var west := _deployed(world, 0, replay)
	var east := _deployed(world, 1, replay)
	assert_eq(west.facing, Vector2.LEFT, "turn towards the western approach")
	assert_eq(east.facing, Vector2.RIGHT, "keep looking towards the eastern approach")
	for unit in west.members:
		assert_eq(SoldierFacing.wanted(world, unit, west), -1, "the idle sprite faces west")
	for unit in east.members:
		assert_eq(SoldierFacing.wanted(world, unit, east), 1, "the idle sprite faces east")
	assert_empty(world.validate())


func test_old_replay_keeps_the_original_manual_post_direction() -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var replay := _posted_replay(db)
	var settings: Dictionary = replay.setup["campaign"]
	settings.erase(CampaignDeployment.MANUAL_GROUND_FACING)
	var world := BattleSetup.from_replay(db, replay)
	assert_eq(_deployed(world, 0, replay).facing, Vector2.RIGHT)


func _posted_replay(db: GameDB) -> Replay:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	state.roster.clear()
	state.reinforce(db.get_unit(&"swordsman"))
	state.reinforce(db.get_unit(&"pikeman"))
	var wall := SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))
	var rear: SiegeSegment = wall.ring.rear_sections()[5]
	var front: SiegeSegment = wall.segments[wall.segments.size() - 6]
	var a := DataConvert.to_int(state.roster[0]["id"])
	var b := DataConvert.to_int(state.roster[1]["id"])
	assert_eq(
		CampaignDeployment.post(state, db, PackedInt32Array([a]), wall.face(rear, 0, 108)), ""
	)
	assert_eq(
		CampaignDeployment.post(state, db, PackedInt32Array([b]), wall.face(front, 0, 108)), ""
	)
	return CampaignBattle.scenario(state, db)


func _deployed(world: SimWorld, slot: int, replay: Replay) -> SimSquad:
	var settings: Dictionary = replay.setup["campaign"]
	var roster: Array = settings["roster"]
	var row: Dictionary = roster[slot]
	return world.get_squad(world.supplies.deployment[DataConvert.to_int(row["id"])])
