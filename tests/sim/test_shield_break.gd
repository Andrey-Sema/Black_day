extends TestCase

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _place(world: SimWorld, at: Vector2) -> SiegeCommand:
	var cmd := SiegeCommand.create(
		world.tick + 1, SiegeCommand.Action.BUILD_WALL, -1, [], SiegeCommand.WALL_ALONG
	)
	cmd.point = at
	assert_eq(cmd.validate(world), "")
	assert_true(world.queue_command(cmd))
	world.step()
	return cmd


func _notice_count(world: SimWorld) -> int:
	var count := 0
	for row: Array in world.siege.notices:
		if str(row[0]) == ShieldBreak.NOTICE:
			count += 1
	return count


func test_joined_wall_builds_call_exactly_one_free_detachment_and_replay() -> void:
	var replay := BattleSetup.commander_replay(71, AssaultDirector.Difficulty.RECRUIT, 0)
	var world := BattleSetup.from_replay(db, replay)
	world.step()
	var director := world.commander
	var fort := world.siege.fortress
	var x := fort.x + 480.0
	var y := world.bounds.position.y + 210.0
	var length := db.siege.number("field_wall_length")
	var money := director.spent
	var west_money := director.west_spent
	var machines := world.siege.machines.size()
	var squads := world.squads.size()
	replay.record(_place(world, Vector2(x, y)))
	replay.record(_place(world, Vector2(x + 154.0, y + length * 2.0)))
	assert_eq(_notice_count(world), 0, "separate pieces are not a line")
	replay.record(_place(world, Vector2(x, y + length)))
	assert_eq(_notice_count(world), 1)
	assert_eq(director.spent, money)
	assert_eq(director.west_spent, west_money)
	assert_eq(world.siege.machines.size(), machines + 3)
	assert_eq(world.squads.size(), squads + 1)
	var lane := fort.section_at(y + length * 0.5).index
	for offset in 3:
		var engine := world.siege.machines[machines + offset]
		assert_eq(engine.target_section, lane)
		assert_true(engine.pos.x > fort.x)
		assert_eq(engine.profile.id, ShieldBreak.ENGINES[offset])
	assert_eq(world.squads.back().def.id, &"sapper")
	assert_eq(world.squads.back().assault_lane, lane)
	replay.record(_place(world, Vector2(x, y + length * 2.0)))
	assert_eq(_notice_count(world), 1)
	assert_eq(world.siege.machines.size(), machines + 3)

	var journal := Replay.from_json(replay.to_json())
	var restored := BattleSetup.from_replay(db, journal)
	for command in journal.commands:
		assert_true(restored.queue_command(command))
	for i in world.tick:
		restored.step()
	assert_eq(restored.checksum(), world.checksum())
	assert_eq(_notice_count(restored), 1)
	assert_true(restored.commander.shield_break_fired)


func test_preparation_wall_line_matches_the_western_approach() -> void:
	var state := CampaignState.start(db, 71, 0, 0)
	state.story_id = db.story.start
	StoryAssault.bind_state(state, db)
	state.fort["west_field"] = true
	state.fort[CampaignFort.WEST_MARCH] = true
	assert_true(CampaignBattle.begin(state, false))
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var ring := preview.siege.fortress.ring
	assert_true(ring != null)
	if ring == null:
		return
	var x := ring.rear_x - 280.0
	var y := preview.bounds.get_center().y - 60.0
	var length := db.siege.number("field_wall_length")
	var prepared := CampaignFort.saved_battle(db, state.fort)
	CampaignFort.restore(prepared, state.fort)
	assert_true(prepared.works.build_wall(Vector2(x, y), false) != null)
	assert_true(prepared.works.build_wall(Vector2(x, y + length), false) != null)
	state.fort = CampaignFort.snapshot(prepared)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.step()
	assert_eq(_notice_count(world), 1)
	var lane := ring.rear_section_at(y + length * 0.5).index
	var machines := world.siege.machines.size()
	for offset in 3:
		var engine := world.siege.machines[machines - 3 + offset]
		assert_eq(engine.target_section, lane)
		assert_true(engine.pos.x < ring.rear_x)
	assert_eq(world.squads.back().assault_lane, lane)


func test_old_journal_and_night_raid_never_spawn_this_group() -> void:
	for raid: bool in [false, true]:
		var replay := BattleSetup.commander_replay(71, AssaultDirector.Difficulty.RECRUIT, 0, raid)
		if not raid:
			replay.setup.erase(ShieldBreak.REPLAY_FLAG)
		var world := BattleSetup.from_replay(db, replay)
		world.step()
		var x := world.siege.fortress.x + 480.0
		var y := world.bounds.position.y + 210.0
		_place(world, Vector2(x, y))
		_place(world, Vector2(x, y + db.siege.number("field_wall_length")))
		assert_eq(world.siege.works.walls.size(), 2)
		assert_eq(_notice_count(world), 0)


func test_enemy_sapper_does_full_damage_to_field_and_fortress_walls() -> void:
	var replay := BattleSetup.commander_replay(71, AssaultDirector.Difficulty.RECRUIT, 0)
	var world := BattleSetup.from_replay(db, replay)
	var siege := world.siege
	var fort := siege.fortress
	var point := Vector2(fort.x + 480.0, world.bounds.position.y + 210.0)
	var section := fort.section_at(point.y)
	var wall := siege.works.build_wall(point, false)
	assert_true(wall != null, "place a field wall on the visible approach")
	if wall == null:
		return
	var sapper := world.spawn_squad(&"sapper", 1, point + Vector2.RIGHT * 15.0, Vector2.LEFT, 1)
	sapper.prev_anchor = sapper.anchor
	var fighter := sapper.members[0]
	fighter.pos = point + Vector2.RIGHT * 15.0
	var health := wall.hp
	assert_true(siege.works.strike(world, fighter, sapper), "real field wall strike")
	assert_eq(health - wall.hp, fighter.def.damage)

	var face := fort.face(section, 1, 4.0)
	fighter.pos = face
	fighter.cooldown_ticks = 0
	siege.wall_guard = 20
	health = section.hp
	assert_true(WallAssault.strike(world, fighter, sapper), "real masonry strike")
	assert_eq(health - section.hp, fighter.def.damage)
	world.commander.shield_break_enabled = false
	fighter.cooldown_ticks = 0
	health = section.hp
	assert_true(WallAssault.strike(world, fighter, sapper), "real masonry strike")
	var ordinary := maxi(1, roundi(fighter.def.damage * db.siege.number("wall_strike_damage")))
	assert_eq(health - section.hp, maxi(1, ordinary * 80 / 100))
