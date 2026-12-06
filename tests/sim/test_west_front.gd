extends TestCase
## Western frontage as an actual physical lane, not a fallback row on the east approach.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func _field() -> SimWorld:
	var world := SimWorld.new(db, 1907, db.siege.march_field(true))
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	world.set_team_advance(1, -1.0)
	var rear := world.siege.fortress.ring
	var defender := world.spawn_squad(
		&"swordsman", 0, Vector2(rear.rear_x + 850.0, rear.south_y - 100.0), Vector2.RIGHT
	)
	defender.stance = SimSquad.Stance.HOLD_GROUND
	return world


func _west_gate(wall: SiegeFortress) -> SiegeSegment:
	for section in wall.ring.rear_sections():
		if section.gate:
			return section
	return null


func _spawn_west(
	world: SimWorld, section: SiegeSegment, kind: StringName = &"swordsman"
) -> SimSquad:
	var wall := world.siege.fortress
	var squad := world.spawn_squad(kind, 1, wall.face(section, 1, 105.0), Vector2.RIGHT)
	squad.assault_lane = section.index
	return squad


func test_new_story_defense_only_expands_west_and_preserves_the_castle() -> void:
	var origin := db.siege.march_field()
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var wall := world.siege.fortress
	var old_wall := SiegeFortress.new(db.siege, origin)
	assert_true(world.commander.west_front)
	assert_eq(world.bounds.position.x, origin.position.x - 300.0)
	assert_eq(world.bounds.end, origin.end, "east edge and map north/south stay put")
	assert_eq(wall.ring.corners, old_wall.ring.corners)
	assert_eq(
		wall.center(wall.segments[wall.gate_index]),
		old_wall.center(old_wall.segments[wall.gate_index])
	)
	assert_eq(wall.bounds, world.bounds)
	var old_state := CampaignState.start(db, 8, 0, 0)
	old_state.story_id = db.story.start
	var legacy := BattleSetup.from_replay(db, CampaignBattle.scenario(old_state, db))
	assert_false(legacy.commander.west_front)
	assert_eq(legacy.bounds, origin)
	var endless := BattleSetup.from_replay(db, BattleSetup.endless_replay(9, 0, 0))
	assert_false(endless.commander.west_front)
	assert_eq(endless.bounds, origin)


func test_west_ram_breaches_gate_and_infantry_then_strikes_keep() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var gate := _west_gate(wall)
	var start := wall.face(gate, 1, 235.0)
	var ram := siege.add_machine(&"ram", gate.index, start)
	var foot := _spawn_west(world, gate)
	var initial_keep := siege.keep.hp
	while world.tick < SimWorld.TICK_RATE * 2:
		world.step()
	assert_false(gate.passable(), "a closed west gate does not admit attackers")
	assert_true(foot.anchor.x < wall.ring.rear_x)
	assert_eq(siege.keep.held_ticks, 0, "the west field is not castle occupancy")
	while world.tick < SimWorld.TICK_RATE * 120 and siege.keep.hp == initial_keep:
		world.step()
	assert_true(ram.pos.x > start.x, "the machine moved east from the west field")
	assert_true(ram.shots > 0, "a west ram actually worked")
	assert_true(gate.passable())
	assert_true(foot.anchor.x > wall.ring.rear_x)
	assert_true(
		siege.keep.hp < initial_keep,
		(
			"west keep hp=%d, tick=%d, foot=%s, keep=%s, winner=%d"
			% [siege.keep.hp, world.tick, foot.anchor, siege.keep.point, siege.winner]
		)
	)
	assert_empty(world.validate())


func test_west_closed_wall_and_non_gate_breach_route_for_cavalry() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.ring.rear_section_at(siege.keep.point.y)
	var cavalry := _spawn_west(world, section, &"gendarme")
	var from := cavalry.anchor
	var target := wall.face(section, 0, 95.0)
	assert_true(wall.blocks_line(from, target, 0.0))
	assert_true(wall.nearest_passage(from, target, cavalry.def.radius) == null)
	siege.damage_wall(world, section, section.hp)
	assert_false(section.gate, "the fixture opens masonry, not an arch")
	assert_eq(wall.nearest_passage(from, target, cavalry.def.radius), section)
	var west_exit := wall.ground_goal(from, target, cavalry.def.radius)
	assert_eq(west_exit, target)
	for i in SimWorld.TICK_RATE * 15:
		world.step()
	assert_true(cavalry.anchor.x > wall.ring.rear_x)
	assert_empty(world.validate())


func test_west_ladder_carriers_deploy_climb_and_exit_inside() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var section := wall.ring.rear_section_at(siege.keep.point.y)
	assert_false(section.gate)
	var ladder := siege.add_machine(&"ladder", section.index, wall.face(section, 1, 155.0))
	var crew := LadderCrew.attach(world, ladder)
	assert_true(crew != null)
	if crew == null:
		return
	assert_eq(crew.facing, Vector2.RIGHT)
	var deployed := false
	var climbed := false
	var descended := false
	for i in SimWorld.TICK_RATE * 55:
		world.step()
		deployed = deployed or ladder.state == SiegeMachine.State.ACCESS
		climbed = climbed or crew.wall_section == section.index
		if climbed and crew.wall_section < 0 and crew.anchor.x > wall.ring.rear_x:
			descended = true
			break
	assert_true(deployed, "LadderCrew moves the western ladder and starts ACCESS")
	assert_true(climbed, "the crew uses actual western rampart slots")
	assert_true(descended, "captured western rampart drops its crew inside the ring")
	assert_true(section.hp > 0, "climb did not depend on a breach")
	assert_empty(world.validate())


func test_shot_targeting_uses_west_tower_at_same_height_as_east() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var east := wall.section_at(siege.keep.point.y)
	var west := wall.ring.rear_section_at(east.center())
	assert_true(WallTowerWorks.build(siege, west.index, &"cannon"))
	assert_true(WallTowerWorks.build(siege, east.index, &"cannon"))
	var west_tower := siege.tower_on(west.index)
	var east_tower := siege.tower_on(east.index)
	assert_true(west_tower.site != east_tower.site)
	assert_eq(west_tower.point(wall), wall.center(west))
	assert_eq(east_tower.point(wall), wall.center(east))
	assert_eq(west_tower.facing(), Vector2.LEFT)
	assert_eq(east_tower.facing(), Vector2.RIGHT)
	assert_eq(WallTowerWorks.section_for(siege.fortress, west_tower.site), west)
	var foot := _spawn_west(world, west)
	var catapult := siege.add_machine(&"catapult", west.index, wall.face(west, 1, 300.0))
	assert_eq(EngineAim.choose(siege, catapult), west_tower)
	assert_true(foot.anchor.x < wall.ring.rear_x)
	world.step()
	assert_true(
		siege.shots.any(
			func(shot: SiegeShot) -> bool: return shot.origin == west_tower.point(wall)
		),
		"a sector cannon aims out and actually shoots"
	)
	siege.damage_wall(world, west, west.hp)
	assert_eq(west_tower.hp, 0)
	assert_true(east_tower.hp > 0)
	assert_empty(world.validate())


func test_separate_budget_funds_both_fronts_and_replays_deterministically() -> void:
	var state := CampaignState.start(db, 191, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.story_id = "last_ember"
	state.phase = CampaignState.Phase.ASSAULT
	state.fort["west_field"] = true
	var setup := CampaignBattle.scenario(state, db)
	var a := BattleSetup.from_replay(db, setup)
	var b := BattleSetup.from_replay(db, Replay.from_dict(setup.to_dict()))
	var wall := a.siege.fortress
	var west := wall.ring.rear_section_at(a.siege.keep.point.y)
	var west_b := b.siege.fortress.segment(west.index)
	# A defending tower prompts a physically western counter-battery. Identical deployments
	# are injected in both fixtures before the waves start.
	a.siege.build_tower(west.index, &"ballista")
	b.siege.build_tower(west_b.index, &"ballista")
	assert_true(a.commander.west_budget > 0, "west has its own budget")
	for i in SimWorld.TICK_RATE * 12:
		a.step()
		b.step()
	assert_eq(a.checksum(), b.checksum())
	assert_true(a.commander.spent > 0 and a.commander.west_spent > 0, "both fronts hired")
	assert_true(a.commander.spent <= a.commander.budget, "east cap")
	assert_true(a.commander.west_spent <= a.commander.west_budget, "west cap")
	assert_true(
		a.commander.budget + a.commander.west_budget + a.camp.spent <= a.commander.budget_ceiling,
		"shared cap"
	)
	var east_count := 0
	var west_count := 0
	for squad in a.squads:
		if squad.team != 1:
			continue
		if wall.west_section(squad.assault_lane):
			west_count += 1
			assert_true(
				squad.anchor.x <= wall.ring.rear_x or squad.wall_section >= 0,
				"west column comes from behind west gate"
			)
		else:
			east_count += 1
	assert_true(east_count > 0 and west_count > 0, "both fronts have squads")
	var west_catapult := false
	for engine in a.siege.machines:
		west_catapult = (
			west_catapult
			or (wall.west_section(engine.target_section) and engine.profile.id == &"catapult")
		)
	assert_true(west_catapult, "west artillery reacts to a west tower")
	assert_empty(a.validate())


func test_camp_rallies_one_free_squad_per_tent_when_both_fronts_are_enabled() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var director := world.commander
	assert_true(director.west_front)
	director.budget = 0
	director.budget_ceiling = 0
	director.west_budget = 0
	world.camp = EnemyCamp.read(
		{"buildings": [], "tents": [{"branch": "swords", "level": 3, "spent": 410}], "stakes": 0}
	)
	var starting := world.allied_squads(1).duplicate()
	for i in range(director.next_wave + 1):
		world.step()
		if director.waves > 0:
			break
	assert_eq(director.waves, 1)
	assert_eq(director.spent, 0)
	assert_eq(director.west_spent, 0)
	var rallied: Array[String] = []
	for squad in world.allied_squads(1):
		if squad.def.id == &"greatsword" and squad not in starting:
			rallied.append("%d at %s" % [squad.id, squad.anchor])
	assert_eq(
		rallied.size(), 1, "one tent, one free squad, no double muster: %s" % ", ".join(rallied)
	)


func test_royal_relief_starts_inside_without_opening_the_west_gates() -> void:
	var world := _field()
	var wall := world.siege.fortress
	var gate := _west_gate(wall)
	var event := SiegeIncidents.new(db.rules.events, {})
	var before := world.squads.size()
	event._king_relief(world)
	assert_eq(world.squads.size() - before, 3)
	assert_false(gate.passable())
	for i in range(before, world.squads.size()):
		var squad := world.squads[i]
		assert_true(squad.king_destination.is_finite())
		assert_true(wall.courtyard_bounds().has_point(squad.anchor))
		for unit in squad.members:
			assert_true(wall.courtyard_bounds().has_point(unit.pos))
	assert_empty(world.validate())


func test_unassigned_archers_cover_both_day_fronts_but_not_the_west_during_a_raid() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	for i in 3:
		state.reinforce(db.get_unit(&"archer"))
	var early := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var west := 0
	var east := 0
	for squad in early.allied_squads(0):
		if squad.def.id != &"archer" or squad.wall_section < 0:
			continue
		if early.siege.fortress.west_section(squad.wall_section):
			west += 1
		else:
			east += 1
	assert_true(east > 0 and west > 0, "the first siege starts with both curtains watched")
	assert_empty(early.validate())
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var night := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_true(night.commander.raid and not night.commander.west_front)
	for squad in night.allied_squads(0):
		if squad.def.id == &"archer" and squad.wall_section >= 0:
			assert_false(night.siege.fortress.west_section(squad.wall_section))
	assert_empty(night.validate())
