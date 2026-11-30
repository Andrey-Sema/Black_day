extends TestCase
## Night raid reinforcements (RaidHireCommand, ReinforcePanel): up to economy.raid_hires
## squads hired during the raid, within the gold the raid began with, paid and enlisted when
## it is over.

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_night_raid_hires_two_squads_and_pays_for_them_after() -> void:
	var state := CampaignState.start(db, 56, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	state.phase = CampaignState.Phase.NIGHT
	assert_true(CampaignBattle.begin(state, true), "the night raid")
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.supplies.raid_room, db.rules.economy.raid_hires)
	var price := state.hire_price(db.get_unit(&"militia"))
	var squads := _defenders(world)
	var too_dear := RaidHireCommand.create(world.tick + 1, &"militia", state.gold + 1)
	assert_false(world.queue_command(too_dear), "more than the raid's gold")
	for i in 2:
		assert_true(world.queue_command(RaidHireCommand.create(world.tick + 1, &"militia", price)))
		world.step()
	assert_eq(_defenders(world), squads + 2, "two squads muster behind the gate")
	var hired := world.get_squad(world.supplies.raid_squads[1])
	assert_eq(hired.team, 0)
	assert_true(hired.anchor.x < world.siege.fortress.x, "inside the walls")
	var third := RaidHireCommand.create(world.tick + 1, &"militia", price)
	assert_false(world.queue_command(third), "two squads a night")
	var copy := RaidHireCommand.from_dict(third.to_dict())
	assert_eq([copy.profile, copy.price, copy.tick], [third.profile, third.price, third.tick])
	var gold := state.gold
	var roster := state.roster.size()
	CampaignBattle._enlist_raid_hires(state, world)
	assert_eq(state.gold, gold - 2 * price, "paid after the raid")
	assert_eq(state.roster.size(), roster + 2, "and kept in the army")
	assert_empty(state.audit())


func test_day_assaults_take_no_raid_hires() -> void:
	var state := CampaignState.start(db, 57, 1, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	assert_eq(world.supplies.raid_room, 0)
	var hire := RaidHireCommand.create(world.tick + 1, &"militia", 10)
	assert_false(world.queue_command(hire), "requires a night raid")


func test_raid_room_stops_at_the_keep_cap() -> void:
	var state := CampaignState.start(db, 58, 1, AssaultDirector.Oath.NIGHT_RAIDS)
	while state.roster.size() < state.squad_cap() - 1:
		state.reinforce(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.raid_room(state), 1, "one place left")
	state.reinforce(db.get_unit(&"militia"))
	assert_eq(CampaignBattle.raid_room(state), 0)


static func _defenders(world: SimWorld) -> int:
	var count := 0
	for squad in world.squads:
		count += int(squad.team == 0)
	return count
