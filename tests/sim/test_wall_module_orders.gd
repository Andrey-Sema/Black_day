extends TestCase
## Preparation and tactical orders share the same physical module reservations.

const ACTION := SiegeCommand.Action

var db: GameDB


func before_each() -> void:
	db = GameDB.load_default(SimWorld.TICK_RATE)


func test_campaign_wall_popup_order_survives_a_checkpoint_and_reserves_four_per_module() -> void:
	var state := CampaignState.start(db, 44, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var section := world.siege.fortress.ring.pieces[1]
	var row: Dictionary
	for entry in state.roster:
		if entry["kind"] == "archer":
			row = entry
			break
	assert_false(row.is_empty())
	if row.is_empty():
		return
	var roster_id := DataConvert.to_int(row["id"])
	var squad_id: int = world.supplies.deployment[roster_id]
	var flow := CampaignFlow.new()
	flow.db = db
	flow.state = state
	var order := SiegeCommand.create(1, ACTION.MOUNT, section.index, [squad_id])
	flow.fortify(world, order)
	assert_eq(flow.requests.size(), 1)
	if flow.requests.is_empty():
		return
	var request := flow.requests[0]
	assert_true(flow._deploy(request[0], request[1]), flow.notice)
	var plan := CampaignDeployment.modules_of(row)
	assert_eq(plan.size(), 2)
	var loaded := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(loaded != null)
	if loaded == null:
		return
	var restored := BattleSetup.from_replay(db, CampaignBattle.scenario(loaded, db))
	var loaded_id: int = restored.supplies.deployment[roster_id]
	var squad := restored.get_squad(loaded_id)
	assert_eq(squad.wall_modules, plan)
	assert_eq(squad.members.size(), 8)
	for module in plan:
		assert_eq(restored.siege.works.defenders_on(restored, module), 4)


func test_mount_order_routes_to_a_side_run_without_using_frontage_indices() -> void:
	var world := SimWorld.new(db, 7, db.siege.march_field())
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	var piece := wall.ring.pieces[1]
	var position := wall.face(piece, 0, 15.0)
	var squad := world.spawn_squad(&"archer", 0, position, Vector2.RIGHT)
	var order := SiegeCommand.create(1, ACTION.MOUNT, piece.index, [squad.id])
	assert_eq(order.validate(world), "")
	order.apply(world)
	assert_true(SiegeOrders.prepare(world, squad))
	assert_eq(squad.wall_modules.size(), 2)
	assert_true(piece.index in squad.wall_modules)
	for module in squad.wall_modules:
		assert_eq(world.siege.works.defenders_on(world, module), 4)


func test_a_rejected_campaign_mount_does_not_forget_the_squads_ground_post() -> void:
	var state := CampaignState.start(db, 2, 0, 0)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var target := wall.ring.pieces[1]
	var row: Dictionary = state.roster[0]
	var id := DataConvert.to_int(row["id"])
	var original := [origin_inside(world).x, origin_inside(world).y]
	row[CampaignDeployment.SPOT] = original
	for piece in wall.ring.pieces:
		if wall.same_run(target, piece):
			world.siege.damage_wall(world, piece, piece.hp)
	state.fort = CampaignFort.snapshot(world.siege)
	assert_false(CampaignDeployment.post(state, db, [id], wall.center(target)).is_empty())
	assert_eq(row[CampaignDeployment.SPOT], original)
	assert_false(row.has(CampaignDeployment.MODULES))


func origin_inside(world: SimWorld) -> Vector2:
	return world.siege.fortress.courtyard_bounds().get_center()


func test_a_blocked_ladder_pair_releases_the_climb_timer_without_mounting() -> void:
	var world := SimWorld.new(db, 7, db.siege.march_field())
	world.siege = SiegeBattle.new(db.siege, world.bounds)
	var wall := world.siege.fortress
	wall.segments[1].tower_profile = &"arrow"
	var section := wall.segments[0]
	var position := wall.face(section, 1, 12.0)
	var attackers := world.spawn_squad(&"swordsman", 1, position, Vector2.LEFT)
	var ladder := world.siege.add_machine(&"ladder", section.index, position)
	ladder.state = SiegeMachine.State.ACCESS
	attackers.climb_machine = ladder.id
	attackers.climb_at = world.tick + SimWorld.TICK_RATE
	assert_eq(
		world.siege.entry_machine(attackers, Vector2(world.siege.objective_x, position.y)), ladder
	)
	assert_false(SiegeOrders.prepare(world, attackers))
	assert_eq(attackers.climb_machine, -1)
	assert_eq(attackers.wall_section, -1)


func test_a_squad_can_push_a_ladder_off_its_second_occupied_module() -> void:
	var world := SimWorld.new(db, 43, db.siege.march_field())
	var siege := SiegeBattle.new(db.siege, world.bounds)
	world.siege = siege
	var wall := siege.fortress
	var post := wall.segments[2]
	var squad := world.spawn_squad(&"archer", 0, wall.face(post, 0, 12.0), Vector2.RIGHT, 8)
	assert_true(siege.mount(world, squad, post))
	if squad.wall_modules.size() != 2:
		fail("expected both modules to be occupied")
		return
	var second := wall.segment(squad.wall_modules[1])
	var ladder := siege.add_machine(&"ladder", second.index, wall.face(second, 1, 1.0))
	ladder.state = SiegeMachine.State.ACCESS
	ladder.ready_at = 2 * SimWorld.TICK_RATE
	var order := SiegeCommand.create(1, ACTION.PUSH, ladder.id, [squad.id])
	assert_eq(order.validate(world), "")
	order.apply(world)
	SiegeOrders.prepare(world, squad)
	assert_false(ladder.active(), "the explicit push works before the automatic garrison response")
	assert_eq(squad.wall_section, post.index, "the squad does not have to move to its own module")


func test_west_garrison_and_gate_controls_use_the_western_modules() -> void:
	var profile := StoryProfile.new()
	var state := profile.prepare(db, db.story.start)
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	var wall := world.siege.fortress
	var west_gates: Array[SiegeSegment] = []
	var rear := wall.ring.rear_sections()
	for piece in rear:
		if piece.gate:
			west_gates.append(piece)
	assert_eq(west_gates.size(), 2)
	if west_gates.size() != 2:
		return
	var row: Dictionary
	for entry in state.roster:
		if StringName(str(entry["kind"])) == &"archer":
			row = entry
			break
	assert_false(row.is_empty())
	if row.is_empty():
		return
	var roster_id := DataConvert.to_int(row["id"])
	var post: Vector2
	for i in range(1, rear.size() - 1):
		if not rear[i].gate and not rear[i + 1].gate:
			post = wall.center(rear[i])
			break
	assert_eq(CampaignDeployment.post(state, db, [roster_id], post), "")
	var modules := CampaignDeployment.modules_of(row)
	assert_eq(modules.size(), 2)
	var saved := CampaignCodec.decode(CampaignCodec.encode(state), db)
	assert_true(saved != null, "campaign checkpoint preserves the west deployment")
	if saved == null:
		return
	assert_true(CampaignBattle.begin(saved, false), "saved defenders can start the battle")
	var resumed := BattleSetup.from_replay(db, CampaignBattle.scenario(saved, db))
	var siege := resumed.siege
	var squad := resumed.get_squad(resumed.supplies.deployment[roster_id])
	assert_eq(squad.wall_modules, modules)
	for module: int in modules:
		assert_true(siege.fortress.west_section(module))
		assert_eq(siege.works.defenders_on(resumed, module), 4)
	var gate := siege.fortress.segment(west_gates[0].index)
	var other := siege.fortress.segment(west_gates[1].index)
	var outside := siege.fortress.face(gate, 1, 80.0)
	var inside := siege.fortress.face(gate, 0, 80.0)
	assert_true(siege.fortress.blocks_line(outside, inside, 0.0))
	for gate_order: ACTION in [
		ACTION.OPEN_GATE, ACTION.LOWER_GRATE, ACTION.RAISE_GRATE, ACTION.CLOSE_GATE
	]:
		var order := SiegeCommand.create(resumed.tick + 1, gate_order, gate.index, [])
		assert_true(resumed.queue_command(order), "the west gate accepts the command")
		resumed.step()
		var open := gate_order in [ACTION.OPEN_GATE, ACTION.RAISE_GRATE]
		assert_eq(gate.passable(), open)
		assert_eq(siege.fortress.blocks_line(outside, inside, 0.0), not open)
		assert_false(other.passable())
	assert_empty(resumed.validate())
