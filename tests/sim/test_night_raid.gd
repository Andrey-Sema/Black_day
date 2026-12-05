extends TestCase
## Night raid entry point, scouting, budget and coordination.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_paid_veteran_raid_fields_two_supported_approaches() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.VETERAN)
	var wall := world.siege.fortress
	var budget := world.commander.budget
	world.step()
	var lanes: Dictionary[int, int] = {}
	for squad in world.squads:
		if squad.team == 1:
			lanes[squad.assault_lane] = lanes.get(squad.assault_lane, 0) + 1
	assert_eq(lanes.size(), 2)
	assert_true(world.commander.spent > budget / 2 and world.commander.spent <= budget)
	var paid := 0
	for squad in world.squads:
		if squad.team == 1 and squad.carried_engine < 0:
			paid += squad.def.cost_gold
	for machine in world.siege.machines:
		paid += DataConvert.to_int(world.commander.rules.engine_cost.get(str(machine.profile.id)))
	assert_eq(paid, world.commander.spent)
	for lane: int in lanes.keys():
		assert_true(lanes[lane] >= 2)
		if not wall.segments[lane].passable():
			assert_true(_engine_for(world, lane), "every closed lane has an opening tool")
		assert_true(
			(
				lane == world.commander.main_section
				or (
					absf(
						(
							wall.segments[lane].center()
							- wall.segments[world.commander.main_section].center()
						)
					)
					>= NightRaid.MIN_FRONT_SEPARATION
				)
			)
		)


func test_smoke_is_delayed_until_the_raid_is_near_the_wall() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.RECRUIT)
	world.step()
	assert_eq(world.commander.smoke_until, 0, "no smoke wasted at the edge")
	var id := world.commander.raid_smoke_squad
	assert_true(id >= 0)
	for i in world.siege.assault_end:
		if world.commander.smoke_until > 0 or world.siege.phase != SiegeBattle.Phase.ASSAULT:
			break
		world.step()
	assert_true(world.commander.smoke_until > world.tick, "smoke went off in live combat")
	assert_true(
		absf(world.commander.smoke.x - world.siege.fortress.x) <= NightRaid.SMOKE_CONTACT,
		"smoke protects troops close enough to be in range"
	)


func test_scouters_ignore_hidden_shooters_but_observe_exposed_ones() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.RECRUIT)
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index]
	var point := wall.face(section, 0, 145.0)
	var not_seen := NightRaid._threat(world, section.index)
	world.spawn_squad(&"crossbowman", 0, point, Vector2.RIGHT)
	assert_eq(NightRaid._threat(world, section.index), not_seen, "troops inside the keep")
	world.spawn_squad(&"crossbowman", 0, wall.face(section, 1, 145.0), Vector2.RIGHT)
	assert_true(NightRaid._threat(world, section.index).x > not_seen.x)


func test_equipment_can_open_intact_masonry_and_spent_charges_finish_weak_sections() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.RECRUIT)
	var wall := world.siege.fortress
	var gate := wall.segments[wall.gate_index]
	var masonry := wall.segments[wall.gate_index + 1]
	assert_eq(NightRaid._equipment(world, gate), &"ram")
	assert_eq(NightRaid._equipment(world, masonry), &"ladder")
	gate.hp = 100
	masonry.hp = 250
	assert_eq(NightRaid._equipment(world, gate), &"petardier")
	assert_eq(NightRaid._equipment(world, masonry), &"miner")


func test_raiders_do_not_spend_on_an_open_gate() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.RECRUIT)
	var wall := world.siege.fortress
	var section := wall.segments[wall.gate_index]
	section.leaves_open = true
	world.step()
	assert_eq(world.commander.main_section, section.index)
	assert_true(not _engine_for(world, section.index))
	for squad in world.squads:
		if squad.team == 1:
			assert_eq(squad.assault_lane, section.index)


func test_story_raid_keeps_the_faction_troop_mix_and_replays_deterministically() -> void:
	var state := CampaignState.start(db, 2104, AssaultDirector.Difficulty.VETERAN, 0)
	state.story_id = "iron_pass"
	state.day = 2
	state.phase = CampaignState.Phase.NIGHT
	CampaignBattle.begin(state, true)
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var copy := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	assert_true(world.front != null)
	if world.front == null:
		return
	world.step()
	copy.step()
	var support := StringName(str(world.front.faction["special"]))
	var found := false
	for squad in world.squads:
		if squad.team == 1 and squad.def.id == support:
			found = true
	assert_true(found, "night raids retain faction support units")
	for i in 180:
		world.step()
		copy.step()
	assert_eq(world.checksum(), copy.checksum())
	assert_empty(world.validate())


func _campaign_raid(difficulty: AssaultDirector.Difficulty) -> SimWorld:
	var state := CampaignState.start(db, 56, difficulty, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = CampaignState.Phase.NIGHT
	CampaignBattle.begin(state, true)
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


static func _engine_for(world: SimWorld, lane: int) -> bool:
	for machine in world.siege.machines:
		if machine.target_section == lane:
			return true
	return false


func test_front_scouts_do_not_count_archers_on_the_back_wall() -> void:
	var world := _campaign_raid(AssaultDirector.Difficulty.RECRUIT)
	var wall := world.siege.fortress
	var front := wall.segments[wall.gate_index]
	var rear := wall.ring.pieces[wall.ring.side_pieces + wall.gate_index]
	var before := NightRaid._threat(world, front.index)
	var archer := world.spawn_squad(&"archer", 0, wall.center(rear), Vector2.RIGHT)
	archer.wall_section = rear.index
	assert_eq(NightRaid._threat(world, front.index), before)
	archer.anchor = wall.center(front)
	archer.wall_section = front.index
	assert_true(NightRaid._threat(world, front.index).x > before.x)
