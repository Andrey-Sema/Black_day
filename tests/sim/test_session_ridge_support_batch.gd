extends TestCase
## Open the real Ridge Pass campaign on the native runner; nothing on the projected board
## is edited to create a vacancy, change the deadline, or evade an owner check.
const Proof = preload("res://src/core/siege_proof.gd")
const C = SiegeSession.Command


class Case:
	var db: GameDB
	var state: CampaignState
	var source: Replay
	var runner: SimRunner


func _ridge(one_hire_slot: bool) -> Case:
	var fixture := Case.new()
	fixture.db = GameDB.load_default(SimWorld.TICK_RATE)
	var profile := StoryProfile.new()
	profile.completed.append(fixture.db.story.start)
	fixture.state = profile.prepare(fixture.db, "ridge_pass")
	assert_true(fixture.state != null)
	if fixture.state == null:
		return null
	if one_hire_slot:
		# Spend actual maintenance gold through the preparation interface.
		while fixture.state.roster.size() + 1 < fixture.state.squad_cap():
			var why := fixture.state.hire(fixture.db, &"militia")
			assert_eq(why, "")
			if not why.is_empty():
				return null
	var began := CampaignBattle.begin(fixture.state, false)
	assert_true(began)
	if not began:
		return null
	fixture.source = CampaignBattle.scenario(fixture.state, fixture.db)
	fixture.runner = SimRunner.new(BattleSetup.from_replay(fixture.db, fixture.source), false)
	var admitted := fixture.runner.begin_assault(fixture.state, 9401)
	assert_true(admitted)
	return fixture if admitted else null


func _queue(fixture: Case, command: SimCommand) -> bool:
	var accepted := fixture.runner.queue_command(command)
	assert_true(accepted)
	if accepted:
		fixture.source.record(command)
	return accepted


func _step_once(fixture: Case, expected_orders: int) -> void:
	var runner := fixture.runner
	assert_eq(runner.world.tick, 0)
	assert_eq(BattleWitness.taken_orders(fixture.source).size(), expected_orders)
	assert_eq(runner.live.owner.frame().commands, 0)
	runner.start(1)
	runner.collect()
	assert_eq(runner.live.stopped, "")
	assert_eq(runner.world.cpp_ticks, 1)
	assert_eq(runner.live.owner.frame().commands, expected_orders)
	assert_empty(runner.world.validate())


func _restore(fixture: Case, expected_orders: int) -> void:
	var world := fixture.runner.world
	var proof := Proof.claim(world)
	assert_false(proof.is_empty())
	var path := "user://ridge_support_native_%d.json" % expected_orders
	var encoded := CampaignCodec.encode(fixture.state)
	var written := BattleSave.write(world, fixture.source, 0, encoded, "", path)
	assert_eq(written, OK)
	if written != OK:
		return
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null)
	if saved == null:
		return
	assert_eq(saved.tick, 1)
	assert_eq(saved.checksum, proof)
	var state := CampaignCodec.decode(saved.campaign, fixture.db, true)
	assert_true(state != null and state.story_id == "ridge_pass")
	if state == null:
		return
	var clean := SimRunner.new(BattleSetup.from_replay(fixture.db, saved.replay), false)
	assert_true(clean.begin_assault(state, 9402))
	if clean.live == null:
		return
	var orders := BattleWitness.taken_orders(saved.replay)
	assert_eq(orders.size(), expected_orders)
	assert_true(clean.live.restore(clean.world, saved.tick, orders, saved.checksum))
	assert_eq(clean.live.owner.frame().commands, expected_orders)
	assert_eq(Proof.claim(clean.world), proof)
	assert_empty(clean.world.events)


func test_ridge_pause_aim_hold_hire_and_keep_accepted_prefix() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fixture := _ridge(true)
	if fixture == null:
		return
	var world := fixture.runner.world
	var engine_id := world.siege.machines[0].id
	var lane := world.siege.fortress.gate_index
	var price: int = world.assault_player.offers.get(&"militia", -1)
	var spent := world.assault_player.spent
	assert_true(price > 0)
	assert_eq(world.assault_player.room_left(), 1)
	assert_eq(world.assault_player.engine_room(world), 0)
	var t0 := Proof.claim(world)
	var owner := fixture.runner.live.owner
	# A structurally invalid suffix must not consume the preceding legal aim or the tick.
	var truncated := PackedInt64Array([C.ADVANCE_ENGINE, engine_id, lane, 0, C.BUILD_CAMP, 0])
	assert_false(owner.step(truncated))
	assert_eq(owner.frame().tick, 0)
	assert_eq(owner.frame().commands, 0)
	assert_eq(Proof.claim(world), t0)
	var commands: Array[SimCommand] = [
		AssaultPlayerCommand.order_engine(1, engine_id, lane),
		AssaultPlayerCommand.order_engine(1, engine_id, lane),
		AssaultPlayerCommand.hold_engine(1, engine_id),
		AssaultPlayerCommand.hire(1, &"militia"),
	]
	for command: SimCommand in commands:
		if not _queue(fixture, command):
			return
	# The displayed world has not changed; shadow validation must reserve the paid slot.
	assert_false(fixture.runner.queue_command(AssaultPlayerCommand.hire(1, &"militia")))
	assert_false(fixture.runner.queue_command(AssaultPlayerCommand.hire_engine(1, &"ram")))
	assert_eq(Proof.claim(world), t0)
	_step_once(fixture, 4)
	assert_eq(world.assault_player.hired.size(), 1)
	assert_eq(world.assault_player.spent, spent + price)
	assert_false(world.siege.get_machine(engine_id).player_ordered)
	_restore(fixture, 4)


func _free_camp_site(world: SimWorld) -> Vector2:
	var camp := StoryFieldCamp.zone(world).grow(-StoryAssault.STEP)
	var step := roundi(StoryAssault.STEP)
	for x: int in range(ceili(camp.position.x), floori(camp.end.x), step):
		for y: int in range(ceili(camp.position.y), floori(camp.end.y), step):
			var at := Vector2(x, y)
			if world.assault_player.field_camp.blocker(world, &"barracks", at).is_empty():
				return at
	return Vector2.INF


func test_ridge_pause_build_then_hire_rejects_overlapping_purchase() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var fixture := _ridge(false)
	if fixture == null:
		return
	var world := fixture.runner.world
	var spot := _free_camp_site(world)
	assert_true(spot.is_finite())
	if not spot.is_finite():
		return
	var town := world.assault_player.field_camp
	var build_price: int = town.offers.get(&"barracks", -1)
	var hire_price: int = world.assault_player.offers.get(&"militia", -1)
	assert_true(build_price > 0 and hire_price > 0)
	var spent := world.assault_player.spent
	var t0 := Proof.claim(world)
	if not _queue(fixture, AssaultPlayerCommand.build_camp(1, &"barracks", spot)):
		return
	if not _queue(fixture, AssaultPlayerCommand.hire(1, &"militia")):
		return
	assert_eq(town.blocker(world, &"infirmary", spot), "")
	var overlap := AssaultPlayerCommand.build_camp(1, &"infirmary", spot)
	assert_false(fixture.runner.queue_command(overlap))
	assert_eq(Proof.claim(world), t0)
	_step_once(fixture, 2)
	assert_eq(world.assault_player.spent, spent + build_price + hire_price)
	assert_eq(world.assault_player.field_camp.at(&"barracks"), spot)
	assert_false(world.assault_player.field_camp.at(&"infirmary").is_finite())
	assert_eq(world.assault_player.hired.size(), 1)
	_restore(fixture, 2)
