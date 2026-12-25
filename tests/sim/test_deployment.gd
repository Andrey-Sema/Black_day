extends TestCase
## Posting squads during campaign preparations (CampaignDeployment) and the battle reward
## rating (CampaignBattle.rating).

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_a_squad_posted_on_the_wall_starts_the_battle_there_and_can_step_down() -> void:
	var state := CampaignState.start(db, 41, 1, 0)
	var pikes := _id(state, "pikeman")
	var wall := _wall(state)
	var section := wall.gate_index + 3
	var top := Vector2(wall.x, wall.segments[section].center())
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([pikes]), top), "")
	var world := _world(state)
	var squad := world.get_squad(world.supplies.deployment[pikes])
	assert_eq(squad.wall_section, section, "the pikemen man the chosen section")
	assert_true(squad.members.all(func(unit: SimUnit) -> bool: return unit.z > 0.0))
	var ground := Vector2(wall.x - 420.0, top.y)
	assert_eq(CampaignDeployment.post(state, db, PackedInt32Array([pikes]), ground), "")
	world = _world(state)
	squad = world.get_squad(world.supplies.deployment[pikes])
	assert_eq(squad.wall_section, -1, "a right click behind the wall takes them down")
	assert_true(squad.anchor.distance_to(ground) < 1.0, "they stand where the player clicked")
	assert_empty(world.validate())


func test_squads_posted_together_share_the_wall_and_the_field() -> void:
	var state := CampaignState.start(db, 42, 1, 0)
	var ids := PackedInt32Array([_id(state, "pikeman"), _id(state, "swordsman")])
	var wall := _wall(state)
	var top := Vector2(wall.x, wall.segments[2].center())
	assert_eq(CampaignDeployment.post(state, db, ids, top), "")
	var world := _world(state)
	var first := world.get_squad(world.supplies.deployment[ids[0]])
	var second := world.get_squad(world.supplies.deployment[ids[1]])
	assert_eq(first.wall_section, 2)
	assert_eq(absi(second.wall_section - 2), 1, "the second squad takes the next section")
	var point := Vector2(wall.x - 600.0, wall.segments[wall.gate_index].center())
	assert_eq(CampaignDeployment.post(state, db, ids, point), "")
	world = _world(state)
	first = world.get_squad(world.supplies.deployment[ids[0]])
	second = world.get_squad(world.supplies.deployment[ids[1]])
	assert_true(first.anchor.distance_to(second.anchor) > 100.0, "a line, not a heap")
	assert_true(first.anchor.x < wall.x and second.anchor.x < wall.x)


func test_posts_are_checked() -> void:
	var state := CampaignState.start(db, 43, 1, 0)
	var wall := _wall(state)
	var pikes := PackedInt32Array([_id(state, "pikeman")])
	state.reinforce(db.get_unit(&"gendarme"))
	var riders := PackedInt32Array([state.next_id - 1])
	var top := Vector2(wall.x, wall.segments[1].center())
	assert_eq(
		CampaignDeployment.post(state, db, riders, top), "Only foot soldiers can man the wall."
	)
	var far := Vector2(-5000.0, 99999.0)
	assert_eq(CampaignDeployment.post(state, db, riders, far), "")
	var world := _world(state)
	var squad := world.get_squad(world.supplies.deployment[riders[0]])
	assert_true(world.bounds.has_point(squad.anchor), "a far click is clamped into the field")
	state.phase = CampaignState.Phase.ASSAULT
	assert_true(
		not CampaignDeployment.post(state, db, pikes, top).is_empty(), "no posting during a battle"
	)


func test_squads_can_be_posted_before_the_walls() -> void:
	var state := CampaignState.start(db, 43, 1, 0)
	state.fort["west_field"] = true
	state.fort[CampaignFort.WEST_MARCH] = true
	state.fort[CampaignFort.CASTLE] = 2
	CampaignFort.refit(state, db)
	var wall := _wall(state)
	wall.reshape(db.siege, 2)
	var id := _id(state, "pikeman")
	var reach := db.siege.number("outside_post_reach")
	var gate := wall.segments[wall.gate_index].center()
	var bastion := wall.ring.bastion_blocks[5]  # the deep one in the middle of the rear
	for at: Vector2 in [
		Vector2(wall.x + 300.0, gate),
		Vector2(wall.x + 3000.0, gate),
		Vector2(wall.ring.rear_x - 400.0, gate),
		Vector2(bastion.position.x - 4.0, bastion.get_center().y),  # at the foot of its face
	]:
		assert_eq(CampaignDeployment.post(state, db, [id], at), "")
		var world := _world(state)
		var squad := world.get_squad(world.supplies.deployment[id])
		var front := at.x > wall.x
		assert_eq(squad.facing, Vector2.RIGHT if front else Vector2.LEFT)
		for unit in squad.members:
			assert_eq(unit.pos.x > wall.x, front, "the squad stands on the chosen side")
			assert_true(front or unit.pos.x < wall.ring.rear_x)
			assert_true(unit.pos.x < wall.x + reach + 200.0, "never in the enemy's camp")
			assert_false(bastion.has_point(unit.pos), "clear of the bastion's masonry")
		assert_empty(world.validate())


func test_the_mounted_general_is_not_given_a_live_wall_post() -> void:
	var state := CampaignState.start(db, 43, 1, 0)
	var id := _id(state, "captain")
	var wall := _wall(state)
	var front := Vector2(wall.x, wall.segments[1].center())
	assert_eq(
		CampaignDeployment.post(state, db, [id], front), "Only foot soldiers can man the wall."
	)
	assert_eq(CampaignDeployment.post(state, db, [id], front + Vector2.LEFT * 400.0), "")


func test_posts_survive_a_save_and_bad_posts_are_rejected() -> void:
	var state := CampaignState.start(db, 44, 1, 0)
	var wall := _wall(state)
	var pikes := _id(state, "pikeman")
	var top := Vector2(wall.x, wall.segments[4].center())
	CampaignDeployment.post(state, db, PackedInt32Array([pikes]), top)
	var copy := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(copy != null, "the save loads")
	var world := _world(copy)
	assert_eq(world.get_squad(world.supplies.deployment[pikes]).wall_section, 4)
	var row: Dictionary = state.roster[0]
	row[CampaignDeployment.SPOT] = ["x", 3]
	assert_false(CampaignDeployment.valid(row))
	row[CampaignDeployment.SPOT] = [10.0, 20.0]
	row[CampaignDeployment.WALL] = -2
	assert_false(CampaignDeployment.valid(row))


func test_a_new_hire_is_selected_for_placement() -> void:
	var menu: CommanderMenu = null  # only the advance request reads the menu
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = CampaignState.start(db, 45, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	flow.receive("hire", "archer")
	assert_true(flow.process(world, menu), "a hire rebuilds the preparations")
	var hired := flow.state.next_id - 1
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var selected := flow.take_focus(world)
	assert_eq(selected, PackedInt32Array([world.supplies.deployment[hired]]))
	var spot := Vector2(world.siege.fortress.x - 500.0, 900.0)
	flow.post(world, selected, spot)
	assert_true(flow.process(world, menu))
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var squad := world.get_squad(world.supplies.deployment[hired])
	assert_true(squad.anchor.distance_to(spot) < 1.0, "the new squad stands at the click")
	assert_eq(flow.take_focus(world), PackedInt32Array([squad.id]), "and stays selected")


## The author's report: every squad had to be hired and dragged to its place one by one.
func test_right_clicks_hire_one_squad_after_another() -> void:
	var menu: CommanderMenu = null
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = CampaignState.start(db, 45, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var men := flow.state.roster.size()
	flow.receive("hire", "archer")
	flow.process(world, menu)
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var selected := flow.take_focus(world)
	var spot := Vector2(world.siege.fortress.x - 500.0, 700.0)
	flow.post(world, selected, spot)
	flow.process(world, menu)
	assert_eq(flow.state.roster.size(), men + 1, "the first click only places the squad")
	for index in range(1, 3):  # two quick clicks before the new squad shows on the screen
		flow.post(world, selected, spot + Vector2(0, 300 * index))
	assert_true(flow.process(world, menu))
	assert_eq(flow.state.roster.size(), men + 3, "every further click hires")
	assert_empty(flow.state.audit())
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	for index in 3:
		var id := flow.state.next_id - 3 + index
		var squad := world.get_squad(world.supplies.deployment[id])
		assert_eq(squad.def.id, &"archer")
		var place := spot + Vector2(0, 300 * index)
		assert_true(
			squad.anchor.distance_to(place) < 1.0, "%d: %s, not %s" % [index, squad.anchor, place]
		)
	selected = flow.take_focus(world)
	flow.stop_recruiting()  # a left click
	flow.post(world, selected, spot + Vector2(0, 900))
	flow.process(world, menu)
	assert_eq(flow.state.roster.size(), men + 3, "after a left click the squad only moves")


func test_a_recruit_without_gold_leaves_the_others_alone() -> void:
	var menu: CommanderMenu = null
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = CampaignState.start(db, 45, 1, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	flow.receive("hire", "archer")
	flow.process(world, menu)
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var selected := flow.take_focus(world)
	var spot := Vector2(world.siege.fortress.x - 500.0, 700.0)
	flow.post(world, selected, spot)
	flow.process(world, menu)
	flow.state.pay("hire", flow.state.gold)
	var men := flow.state.roster.size()
	flow.post(world, selected, spot + Vector2(0, 200))
	flow.process(world, menu)
	assert_eq(flow.state.roster.size(), men)
	assert_false(flow.notice.is_empty(), "the player reads why")
	world = BattleSetup.from_replay(db, CampaignBattle.scenario(flow.state, db))
	var squad := world.get_squad(world.supplies.deployment[flow.state.next_id - 1])
	assert_true(squad.anchor.distance_to(spot) < 1.0, "the last squad keeps its place")


func test_the_battle_reward_grows_with_a_clean_defence() -> void:
	var economy := db.rules.economy
	assert_eq(CampaignBattle.rating(economy, 0), CampaignBattle.Rating.EXCELLENT)
	assert_eq(CampaignBattle.rating(economy, 1), CampaignBattle.Rating.GOOD)
	assert_eq(CampaignBattle.rating(economy, 2), CampaignBattle.Rating.GOOD)
	assert_eq(CampaignBattle.rating(economy, 3), CampaignBattle.Rating.NORMAL)
	assert_eq(CampaignBattle.reward_percent(economy, CampaignBattle.Rating.EXCELLENT), 180)
	assert_eq(CampaignBattle.reward_percent(economy, CampaignBattle.Rating.GOOD), 140)
	assert_eq(CampaignBattle.reward_percent(economy, CampaignBattle.Rating.NORMAL), 100)
	var state := CampaignState.start(db, 46, 0, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	world.siege.winner = 0
	var gold := state.gold
	assert_true(CampaignBattle.settle(state, world))
	var loot := roundi(world.supplies.kills * economy.loot_per_kill) + world.supplies.bounty
	assert_eq(state.gold - gold, (economy.assault_reward + loot) * 180 / 100 + 875)
	assert_eq(state.last_rating, CampaignBattle.Rating.EXCELLENT)
	assert_true(state.summary.contains("Excellent"), state.summary)
	assert_empty(state.audit(), "the larger reward passes the ledger audit")


func test_stronger_kills_pay_a_larger_bounty() -> void:
	var economy := db.rules.economy
	assert_eq(economy.kill_bounty, [0, 1, 1, 3, 3] as Array[int], "0 / +1 / +3 gold by tier")
	var state := CampaignState.start(db, 48, 0, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var tiers: Array[StringName] = [&"militia", &"pikeman", &"halberdier", &"gendarme"]
	for kind in tiers:
		var squad := world.spawn_squad(kind, 1, Vector2(1800.0, 600.0), Vector2.LEFT)
		for unit in squad.members:
			Combat.apply_damage(world, unit, unit.hp + 50, unit.pos)
	var size := func(kind: StringName) -> int: return world.db.get_unit(kind).squad_size
	var expected: int = (
		size.call(&"militia") * 0
		+ size.call(&"pikeman") * 1
		+ (size.call(&"halberdier") + size.call(&"gendarme")) * 3
	)
	assert_eq(world.supplies.bounty, expected, "tier 1: 0, tier 3: +1, tiers 4-5: +3")
	world.siege.winner = 0
	state.pay("hire", 600)  # room below gold_limit for the whole reward
	var gold := state.gold
	assert_true(CampaignBattle.settle(state, world))
	var raw := roundi(world.supplies.kills * economy.loot_per_kill) + expected
	assert_eq(
		state.gold - gold,
		(economy.assault_reward + raw * 106 / 100) * 180 / 100 + world.supplies.kills + 875
	)
	assert_empty(state.audit(), "the bounty passes the ledger audit")


func test_opening_grant_and_legacy_salvage_preserve_existing_ceilings() -> void:
	var state := CampaignState.start(db, 50, 0, 0)
	assert_eq(state.gold, 7290)
	assert_eq(state.economy.story_base_gold, 6540)
	var supplies := BattleSupplies.new({}, state.economy)
	supplies.bounty = 500
	assert_eq(supplies.salvage(state, false, db.story), 530)
	state.story_id = "raven_keep"
	assert_eq(supplies.salvage(state, false, db.story), 424, "106% of the former 400")
	supplies.bounty = 2000
	assert_eq(supplies.salvage(state, false, db.story), 850, "story assault cap unchanged")
	assert_eq(supplies.salvage(state, true, db.story), 300, "story raid cap unchanged")
	state.open_balance("start", 2295)
	assert_empty(state.audit(), "legacy opening gold remains valid")
	state.open_balance("start", 2845)
	assert_false(state.audit().is_empty(), "unapproved opening amount is still rejected")


func test_losing_squads_lowers_the_rating() -> void:
	var state := CampaignState.start(db, 47, 0, 0)
	assert_true(CampaignBattle.begin(state, false))
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wiped := 0
	for roster_id: int in world.supplies.deployment:
		if wiped == 3:
			break
		var squad := world.get_squad(world.supplies.deployment[roster_id])
		for unit in squad.members:
			unit.hp = 0
		squad.members.clear()
		wiped += 1
	world.siege.winner = 0
	assert_true(CampaignBattle.settle(state, world))
	assert_eq(state.last_rating, CampaignBattle.Rating.NORMAL)
	assert_true(state.summary.contains("Normal"), state.summary)


func _world(state: CampaignState) -> SimWorld:
	return BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))


func _wall(state: CampaignState) -> SiegeFortress:
	return SiegeFortress.new(db.siege, CampaignFort.field_for(db, state.fort))


static func _id(state: CampaignState, kind: String) -> int:
	for row in state.roster:
		if str(row["kind"]) == kind:
			return DataConvert.to_int(row["id"])
	return -1


func test_the_send_up_button_posts_squads_during_preparations() -> void:
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = CampaignState.start(db, 48, 1, 0)
	var pikes := _id(flow.state, "pikeman")
	var world := _world(flow.state)
	var squad_ids := PackedInt32Array([world.supplies.deployment[pikes]])
	var section := world.siege.fortress.gate_index + 4
	flow.fortify(world, SiegeCommand.create(0, SiegeCommand.Action.MOUNT, section, squad_ids))
	assert_true(flow.process(world, null))
	world = _world(flow.state)
	assert_eq(world.get_squad(world.supplies.deployment[pikes]).wall_section, section)
