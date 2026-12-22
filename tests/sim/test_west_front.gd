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
	assert_true(wall.west_march)
	assert_eq(wall.work_bounds(), db.siege.march_field(true), "do not allow spawn blocking")
	assert_eq(world.bounds.position.x, origin.position.x - 300.0 - SiegeCatalog.WEST_MARCH_EXTRA)
	assert_eq(world.bounds.end, origin.end, "east edge and map north/south stay put")
	assert_eq(wall.ring.corners, old_wall.ring.corners)
	assert_eq(
		wall.center(wall.segments[wall.gate_index]),
		old_wall.center(old_wall.segments[wall.gate_index])
	)
	var wings := Vector2(0.0, db.siege.number("march_wings"))
	assert_eq(wall.bounds, Rect2(world.bounds.position + wings, world.bounds.size - wings * 2.0))
	var old_replay := Replay.from_dict(replay.to_dict())
	var old_settings: Dictionary = old_replay.setup["campaign"]
	(old_settings["fort"] as Dictionary).erase(CampaignFort.WEST_MARCH)
	var short_approach := BattleSetup.from_replay(db, old_replay)
	assert_false(short_approach.siege.fortress.west_march)
	assert_eq(short_approach.bounds, db.siege.march_field(true))
	assert_true(short_approach.commander.west_front)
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
	db.rules.director.story_catapult_cap[0] = 3  # Act 1 brings one; the west needs its own
	var state := CampaignState.start(db, 191, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.story_id = "bellfoundry"
	state.phase = CampaignState.Phase.ASSAULT
	state.fort["west_field"] = true
	var setup := CampaignBattle.scenario(state, db)
	var a := BattleSetup.from_replay(db, setup)
	assert_true(a.siege.fortress.west_march, "existing campaign save upgrades on the new day")
	assert_false(state.fort.has(CampaignFort.WEST_MARCH), "scenario does not mutate a save")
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
				(
					squad.anchor.x <= wall.ring.rear_x
					or squad.wall_section >= 0
					or squad.def.has_tag(&"flyer")
				),  # wings cross the wall to the garrison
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


func test_legacy_unassigned_archers_cover_both_day_fronts_but_not_the_west_during_a_raid() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	for i in 3:
		state.reinforce(db.get_unit(&"archer"))
	var replay := CampaignBattle.scenario(state, db)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase(CampaignDeployment.WELL_MUSTER)
	var early := BattleSetup.from_replay(db, replay)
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
	var night_replay := CampaignBattle.scenario(state, db)
	var night_configuration: Dictionary = night_replay.setup["campaign"]
	night_configuration.erase(CampaignDeployment.WELL_MUSTER)
	var night := BattleSetup.from_replay(db, night_replay)
	assert_true(night.commander.raid and not night.commander.west_front)
	for squad in night.allied_squads(0):
		if squad.def.id == &"archer" and squad.wall_section >= 0:
			assert_false(night.siege.fortress.west_section(squad.wall_section))
	assert_empty(night.validate())


func test_modern_shooters_can_be_posted_to_both_fronts_from_well_muster() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	state.reinforce(db.get_unit(&"archer"))
	state.reinforce(db.get_unit(&"archer"))
	var preview := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := preview.siege.fortress
	var ids := PackedInt32Array()
	for row in state.roster:
		if str(row["kind"]) == "archer":
			var id := DataConvert.to_int(row["id"])
			ids.append(id)
			var squad := preview.get_squad(preview.supplies.deployment[id])
			assert_eq(squad.wall_section, -1)
	var east := wall.segments[wall.segments.size() / 2 - wall.lane_stride]
	var west: SiegeSegment = wall.ring.rear_sections()[5]
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([ids[0]]), wall.center(east)), "")
	var rear := wall.ring.rect(west).get_center()
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([ids[1]]), rear), "")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var primary := world.get_squad(world.supplies.deployment[ids[0]])
	var secondary := world.get_squad(world.supplies.deployment[ids[1]])
	assert_true(
		primary.wall_section >= 0 and not world.siege.fortress.west_section(primary.wall_section)
	)
	assert_true(
		secondary.wall_section >= 0 and world.siege.fortress.west_section(secondary.wall_section)
	)
	assert_empty(world.validate())


func test_west_watchtower_spots_for_nearby_guns_and_shows_the_true_range() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var rear := wall.ring.rear_sections()
	var watch_section := rear[6]
	var gun_section := rear[9]
	siege.build_tower(watch_section.index, &"watch")
	siege.build_tower(gun_section.index, &"cannon")
	siege.build_tower(9, &"cannon")
	var gun := siege.tower_on(gun_section.index)
	var east_gun := siege.tower_on(9)
	assert_true(gun != null and east_gun != null)
	var help := Vector2(siege.catalog.number("watch_damage"), siege.catalog.number("watch_reach"))
	assert_eq(
		TowerSupport.spotting(siege, gun), help, "the western spotter reaches its western gun"
	)
	assert_eq(TowerSupport.spotting(siege, east_gun), Vector2.ZERO, "separate curtain")
	var plain := TowerLines.reach(siege, gun)
	var rings := RangeRings.rings(world, Selection.new(0), Vector2.INF, false, &"", gun)
	assert_eq(rings.size(), 1)
	var displayed: float = rings[0][1]
	assert_eq(displayed, plain * (1.0 + help.y), "displayed and real firing ranges agree")
	watch_section.captured = true
	assert_eq(TowerSupport.spotting(siege, gun), Vector2.ZERO, "captured watchtower is silent")


func test_west_arcane_ward_and_countermine_work_on_their_own_curtain() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var rear := wall.ring.rear_sections()
	var ward_section := rear[6]
	var repair_section := rear[9]
	var wounded := rear[10]
	var untouched := wall.segments[10]
	var rubble := rear[11]
	siege.build_tower(ward_section.index, &"arcane")
	siege.build_tower(repair_section.index, &"trapper")
	assert_eq(Misfortune.ward(world), db.rules.misfortune.arcane_ward)
	ward_section.captured = true
	assert_eq(Misfortune.ward(world), 1.0)
	var captured_tower := siege.tower_on(ward_section.index)
	captured_tower.hp -= 50
	var captured_hp := captured_tower.hp
	siege.damage_wall(world, wounded, 70)
	siege.damage_wall(world, untouched, 70)
	siege.damage_wall(world, rubble, rubble.hp)
	var miner := siege.add_machine(&"miner", wounded.index, wall.face(wounded, 1, 10.0))
	miner.state = SiegeMachine.State.WORK
	var tower := siege.tower_on(repair_section.index)
	assert_true(TowerSupport.work(world, siege, tower, tower.reach(siege.catalog), 30))
	assert_eq(wounded.hp, wounded.max_hp - 40)
	assert_eq(untouched.hp, untouched.max_hp - 70, "does not repair the opposite curtain")
	assert_eq(rubble.hp, 0, "automatic sapper pulse does not rebuild a breach")
	assert_true(miner.hp < miner.profile.hp)
	assert_eq(captured_tower.hp, captured_hp, "captured towers are not mended")


func test_only_the_burning_west_gate_takes_fire_and_warns_the_player() -> void:
	var world := _field()
	var siege := world.siege
	var wall := siege.fortress
	var west := _west_gate(wall)
	var east := wall.segments[wall.gate_index]
	var west_hp := west.hp
	var east_hp := east.hp
	SiegeHazards.ignite_near(world, siege, wall.center(west), 20.0)
	assert_true(west.heat_until > world.tick, "the fire reaches the western gate")
	assert_eq(east.heat_until, 0, "does not ignite the opposite gate")
	SiegeHazards.update(world, siege)
	assert_eq(west.hp, west_hp - roundi(siege.catalog.number("fire_damage")))
	assert_eq(east.hp, east_hp)
	var ram := siege.add_machine(&"ram", west.index, wall.face(west, 1, 5.0))
	ram.state = SiegeMachine.State.WORK
	assert_true(BattleFeedback.gate_in_danger(siege), "west gate ram triggers the same warning")


func test_west_support_rules_are_versioned_in_campaign_replays() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var replay := CampaignBattle.scenario(state, db)
	var new_world := BattleSetup.from_replay(db, replay)
	var new_copy := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	assert_true(new_world.siege.west_support_v2)
	assert_true(new_copy.siege.west_support_v2)
	assert_eq(new_world.checksum(), new_copy.checksum())
	replay.setup.erase(SiegeBattle.WEST_SUPPORT_V2)
	var old_world := BattleSetup.from_replay(db, replay)
	assert_false(old_world.siege.west_support_v2)
	assert_true(old_world.siege.fortress.west_field, "pre-fix western geometry stays intact")
	var west := _west_gate(old_world.siege.fortress)
	SiegeHazards.ignite_near(
		old_world, old_world.siege, old_world.siege.fortress.center(west), 20.0
	)
	assert_eq(west.heat_until, 0, "old replays retain the old gate fire rules")
	var east_world := BattleSetup.from_replay(db, BattleSetup.endless_replay(9, 0, 0))
	assert_false(east_world.siege.west_support_v2)


func test_west_reinforcement_charges_once_and_survives_replay() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var west := wall.ring.rear_sections()[6]
	var gate := _west_gate(wall)
	var east := wall.segments[6]
	var action := SiegeCommand.Action.UPGRADE_WALL
	state.open_balance("carry", 2500)
	var gold := state.gold
	assert_eq(CampaignFort.change(state, db, action, west.index, &""), "")
	assert_eq(state.gold, gold - state.economy.wall_upgrade_cost)
	assert_false(CampaignFort.change(state, db, action, west.index, &"").is_empty())
	assert_false(CampaignFort.change(state, db, action, gate.index, &"").is_empty())
	assert_eq(state.gold, gold - state.economy.wall_upgrade_cost, "refusals do not charge again")
	assert_empty(state.audit())
	var replay := CampaignBattle.scenario(state, db)
	var rebuilt := BattleSetup.from_replay(db, Replay.from_dict(replay.to_dict()))
	var rear := rebuilt.siege.fortress.segment(west.index)
	assert_eq(rear.level, 2)
	assert_eq(rear.max_hp, west.max_hp + roundi(db.siege.number("wall_upgrade_hp")))
	assert_eq(rear.hp, rear.max_hp)
	assert_eq(rebuilt.siege.fortress.segment(east.index).level, 1)
	assert_eq(rebuilt.siege.fortress.segment(gate.index).level, 1)
	var config: Dictionary = replay.setup["campaign"]
	assert_true(CampaignCodec.valid_battle(config, db))
	var saved: Dictionary = config["fort"]
	var levels: Dictionary = saved["wall_levels"]
	levels[str(gate.index)] = 2
	assert_false(CampaignCodec.valid_battle(config, db), "a forged gate tier is rejected")


func test_west_reinforcement_popup_targets_the_selected_west_section() -> void:
	var panel := SiegePanel.new()
	tree.root.add_child(panel)
	var emitted: Array[int] = []
	panel.order_requested.connect(
		func(operation: SiegeCommand.Action, index: int, _kind: StringName, _site: int) -> void:
			emitted.assign([operation, index])
	)
	var west := _field().siege.fortress.ring.rear_sections()[6]
	panel.choose_perimeter(west.index, false)
	panel.request(SiegeCommand.Action.UPGRADE_WALL)
	assert_eq(emitted, [SiegeCommand.Action.UPGRADE_WALL, west.index])
	panel.free()


func test_story_day_purse_splits_seventy_thirty_and_the_west_spends_its_share() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var director := world.commander
	var purse := director.budget + director.west_budget
	var share := db.rules.director.west_front_share_percent
	assert_eq(share, 30, "the east takes 70%, the west 30%")
	assert_near(float(director.west_budget), float(purse * share / 100), 1.0, "west share")
	for i in director.next_wave + 2:
		world.step()
	assert_eq(director.waves, 1)
	# The first wave spends its part of the western purse, not a fixed couple of squads.
	var allowance := director.west_budget / director.wave_count
	assert_true(
		director.west_spent * 10 >= allowance * 7,
		"west spent %d of a %d allowance" % [director.west_spent, allowance]
	)
	assert_true(director.west_spent <= director.west_budget)
	assert_empty(world.validate())


func test_legacy_west_defenders_face_west_and_broken_ones_shelter_in_the_keep() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	for i in 3:
		state.reinforce(db.get_unit(&"archer"))
	var replay := CampaignBattle.scenario(state, db)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase(CampaignDeployment.WELL_MUSTER)
	var world := BattleSetup.from_replay(db, replay)
	var wall := world.siege.fortress
	var watched := 0
	for squad in world.allied_squads(0):
		if squad.wall_section < 0 or squad.def.id != &"archer":
			continue
		var west := wall.west_section(squad.wall_section)
		watched += 1 if west else 0
		assert_true(
			squad.facing.x < 0.0 if west else squad.facing.x > 0.0,
			"section %d looks out over its own wall" % squad.wall_section
		)
		assert_eq(BattleMorale.front(world, squad).x, squad.facing.x)
	assert_true(watched > 0, "a western post was manned")
	var keep := world.siege.keep.point
	var fugitive := world.spawn_squad(
		&"swordsman", 0, Vector2(wall.ring.rear_x + 120.0, keep.y + 40.0), Vector2.LEFT
	)
	fugitive.routed = true
	var unit := fugitive.members[0]
	var start := unit.pos.distance_to(keep)
	for i in 20:
		world.morale.move_fugitive(world, unit, fugitive)
	assert_true(unit.pos.distance_to(keep) < start, "runs to the keep, not out of the west gate")
	var raider := world.spawn_squad(
		&"swordsman", 1, wall.face(_west_gate(wall), 1, 200.0), Vector2.RIGHT
	)
	raider.assault_lane = _west_gate(wall).index
	assert_eq(BattleMorale.front(world, raider), Vector2.RIGHT, "the west column faces east")


func test_legacy_two_fronts_hold_a_third_of_the_melee_reserve_inside_the_west_wall() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	for i in 3:
		state.reinforce(db.get_unit(&"swordsman"))
	var replay := CampaignBattle.scenario(state, db)
	var configuration: Dictionary = replay.setup["campaign"]
	configuration.erase(CampaignDeployment.WELL_MUSTER)
	var world := BattleSetup.from_replay(db, replay)
	var wall := world.siege.fortress
	assert_true(wall.west_field)
	var west := 0
	var east := 0
	for squad in world.allied_squads(0):
		if squad.def.is_ranged() or squad.wall_section >= 0 or squad.def.id == &"captain":
			continue
		var inside := squad.anchor.x > wall.ring.rear_x and squad.anchor.x < wall.x
		assert_true(inside, "%s waits inside the walls" % squad.def.id)
		if squad.anchor.x < world.siege.keep.point.x:
			west += 1
			assert_true(squad.facing.x < 0.0, "the western reserve looks west")
		else:
			east += 1
	assert_true(west > 0, "part of the reserve guards the western curtain")
	assert_true(east >= west * 2 - 1, "most of the reserve stays with the eastern main front")
