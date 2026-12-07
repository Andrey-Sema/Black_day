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


func test_open_west_gate_attracts_a_paid_night_detachment() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	state.difficulty = AssaultDirector.Difficulty.VETERAN
	state.day = 2
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var copy := BattleSetup.from_replay(db, Replay.from_json(replay.to_json()))
	var wall := world.siege.fortress
	assert_true(wall.west_field)
	var gate: SiegeSegment
	for piece in wall.ring.rear_sections():
		if piece.gate:
			gate = piece
			break
	gate.leaves_open = true
	copy.siege.fortress.segment(gate.index).leaves_open = true
	world.step()
	copy.step()
	var west: Array[SimSquad] = []
	var paid := 0
	var east := 0
	for squad in world.allied_squads(1):
		if squad.carried_engine < 0:
			paid += squad.def.cost_gold
		if squad.assault_lane == gate.index:
			west.append(squad)
			assert_true(squad.anchor.x < wall.ring.rear_x)
		elif not wall.west_section(squad.assault_lane):
			east += 1
	for machine in world.siege.machines:
		paid += DataConvert.to_int(world.commander.rules.engine_cost.get(str(machine.profile.id)))
	assert_eq(west.size(), 2, "the open gate draws the supported diversion")
	assert_true(east >= 2, "the original raid still presses from the east")
	assert_eq(paid, world.commander.spent)
	assert_eq(world.commander.west_spent, 0, "the west has no second purse at night")
	assert_true(paid <= world.commander.budget and paid <= world.commander.budget_ceiling)
	assert_false(_engine_for(world, gate.index), "do not buy a ram for an open gate")
	for i in 18 * SimWorld.TICK_RATE:
		world.step()
		copy.step()
	var crossed := false
	for squad in west:
		crossed = crossed or squad.anchor.x > wall.ring.rear_x + wall.half_width
	assert_true(crossed, "a real paid squad got through the gate")
	assert_eq(world.checksum(), copy.checksum())
	assert_empty(world.validate())


func test_a_damaged_west_gate_gets_a_ram_only_in_new_raid_replays() -> void:
	var state := StoryProfile.new().prepare(db, db.story.start)
	state.difficulty = AssaultDirector.Difficulty.VETERAN
	state.day = 2
	var layout := SiegeBattle.new(db.siege, db.siege.march_field(true))
	CampaignFort.wear_castle(layout, state.fort)  # the scene's castle and its rear gates
	var gate: SiegeSegment
	for section in layout.fortress.ring.rear_sections():
		if section.gate:
			gate = section
			break
	gate.hp = 520
	CampaignPerimeter.snapshot(layout, state.fort)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true))
	var replay := CampaignBattle.scenario(state, db)
	var world := BattleSetup.from_replay(db, replay)
	var old_replay := Replay.from_json(replay.to_json())
	var old_settings: Dictionary = old_replay.setup["campaign"]
	old_settings.erase("west_raid")
	var old_world := BattleSetup.from_replay(db, old_replay)
	assert_true(world.commander.west_raid)
	assert_false(old_world.commander.west_raid)
	assert_eq(old_world.bounds, world.bounds, "stored west map stays expanded")
	assert_eq(world.commander.budget, old_world.commander.budget, "no extra raid budget")
	world.step()
	old_world.step()
	assert_false(_engine_for(old_world, gate.index), "pre-upgrade raid behavior stays available")
	var ram: SiegeMachine
	var paid := 0
	for machine in world.siege.machines:
		paid += DataConvert.to_int(world.commander.rules.engine_cost.get(str(machine.profile.id)))
		if machine.target_section == gate.index:
			ram = machine
	for squad in world.allied_squads(1):
		if squad.carried_engine < 0:
			paid += squad.def.cost_gold
	assert_eq(paid, world.commander.spent)
	assert_true(paid <= world.commander.budget)
	assert_true(ram != null and ram.profile.id == &"ram")
	if ram == null:
		return
	var start := ram.pos.x
	assert_true(start < world.siege.fortress.ring.rear_x - 770.0)
	assert_true(start > world.bounds.position.x)
	for i in 55 * SimWorld.TICK_RATE:
		var section := world.siege.fortress.segment(gate.index)
		if section.passable():
			break
		world.step()
	assert_true(ram.pos.x > start and ram.shots > 0)
	assert_true(
		world.siege.fortress.segment(gate.index).passable(), "the distant ram opens the west gate"
	)
	assert_empty(world.validate())
