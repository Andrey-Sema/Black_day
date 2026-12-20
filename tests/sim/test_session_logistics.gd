extends TestCase
## Genuine Ridge commands: no injected camp, fake free slot or forced deadline.
const Day = preload("res://src/sim/siege/siege_session_day.gd")
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const Fixture = preload("res://tests/sim/test_session_campaign.gd")
const Site = preload("res://tests/sim/test_story_field_camp.gd")
const C = SiegeSession.Command


func _build(w: SimWorld, owner: SiegeSession, index: int) -> bool:
	var key := StoryFieldCamp.BUILDINGS[index]
	var pos := Site.new()._site(w, key)
	assert_true(pos.is_finite())
	assert_true(w.queue_command(AssaultPlayerCommand.build_camp(w.tick + 1, key, pos)))
	var packet := PackedInt64Array([C.BUILD_CAMP, index, pos.x, pos.y])
	if index > 0:
		var before := owner.snapshot()
		assert_false(owner.step(PackedInt64Array([C.BUILD_CAMP, index - 1, pos.x, pos.y])))
		assert_true(owner.snapshot() == before)
	return owner.step(packet)


func _replace(w: SimWorld, owner: SiegeSession) -> bool:
	assert_true(w.queue_command(AssaultPlayerCommand.hire_engine(w.tick + 1, &"ladder")))
	return owner.step(PackedInt64Array([C.BUY_ENGINE, SiegeSession.ENGINES.find(&"ladder")]))


func _dispatch(w: SimWorld, owner: SiegeSession) -> bool:
	var machine := w.siege.machines.back() as SiegeMachine
	var site := w.siege.fortress.gate_index
	assert_eq(machine.profile.id, &"ladder")
	assert_true(w.queue_command(AssaultPlayerCommand.order_engine(w.tick + 1, machine.id, site)))
	return owner.step(PackedInt64Array([C.ADVANCE_ENGINE, machine.id, site, 0]))


func _run_day(db: GameDB, state: CampaignState, day: Day, gen: int, first: bool) -> SimWorld:
	var w := BattleSetup.from_replay(db, CampaignBattle.scenario(state, db))
	w.native = null
	w.grid.target_mirror = null
	w.soldier_batch = null
	var owner := day.session
	var recorder := Recorder.new()
	var fixture := Fixture.new()
	var orders := fixture._orders(w)
	assert_empty(fixture.failures)
	var bought := false
	var sent := false
	assert_true(recorder.capture(w, gen) == owner.snapshot())
	for t in range(1, w.siege.assault_end + 1):
		var valid := false
		if t == 1:
			valid = owner.step(orders)
		elif first and t < 6:
			valid = _build(w, owner, t - 2)
		elif first and not bought and w.assault_player.engine_room(w) > 0:
			bought = true
			valid = _replace(w, owner)
		elif bought and not sent:
			sent = true
			valid = _dispatch(w, owner)
		else:
			valid = owner.step()
		if not valid:
			fail("command refused t%d" % t)
			return null
		w.step()
		var a := recorder.capture(w, gen)
		var b := owner.snapshot()
		if a != b:
			for j in mini(a.size(), b.size()):
				if a[j] != b[j]:
					fail("day %d t%d [%d] %d != %d" % [gen, t, j, a[j], b[j]])
					return null
			fail("length mismatch at %d" % t)
			return null
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	if first:
		assert_true(sent)
		assert_eq(w.assault_player.field_camp.entries.size(), 4)
	var report: Dictionary = owner._native.call(&"receipt", gen, w.tick)
	assert_eq(report.engines, w.assault_player.engine_purchases)
	assert_eq(report.camp_spent, w.assault_player.field_camp.spent)
	assert_eq(report.camp_stock, w.assault_player.field_camp.powder_left)
	for kind in w.assault_player.field_camp.entries:
		var machine: SiegeMachine = w.assault_player.field_camp.entries[kind]
		var i := StoryFieldCamp.BUILDINGS.find(kind)
		assert_eq(report.camp_sites[i], machine.pos)
		assert_eq(report.camp_hp[i], machine.hp)
	return w


func _campaign(seed_value: int, days: int) -> void:
	var db := GameDB.load_default(20)
	var story := StoryProfile.new()
	story.completed.append(db.story.start)
	var state := story.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	var other := StoryCodec.decode(StoryCodec.encode(story), db)
	for i in days:
		var gen := seed_value * 10 + i
		assert_true(CampaignBattle.begin(story.battle, false))
		assert_true(CampaignBattle.begin(other.battle, false))
		var owner := Day.new()
		var ok := owner.begin(other.battle, db, gen)
		if not NativeBridge.enabled or not NativeBridge.available():
			assert_false(ok)
			return
		if not ok:
			fail("cold start rejected %d" % gen)
			return
		var result := _run_day(db, story.battle, owner, gen, i == 0)
		if result == null:
			return
		assert_eq(result.tick, 3800)
		var plan := result.assault_player.director.policy
		if seed_value == 71:
			if i == 1:
				assert_eq(plan, ExpeditionDirector.Plan.RAID)
				assert_eq(result.assault_player.field_camp.inherited.size(), 4)
		else:
			assert_eq(plan, ExpeditionDirector.Plan.RAID + seed_value - 1522)
		assert_true(CampaignBattle.settle(story.battle, result))
		assert_true(owner.settle(other.battle, gen))
		assert_false(owner.settle(other.battle, gen))
		var save := StoryCodec.encode(other)
		assert_true(save == StoryCodec.encode(story))
		if i + 1 < days:
			story = StoryCodec.decode(StoryCodec.encode(story), db)
			other = StoryCodec.decode(save, db)


func test_camp_after_save_load_and_new_orders() -> void:
	_campaign(71, 2)


func test_raid() -> void:
	_campaign(1522, 1)


func test_sweep() -> void:
	_campaign(1523, 1)


func test_breakout() -> void:
	_campaign(1524, 1)


func test_native_replacement_uses_a_real_vacancy_and_survives_continue() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	BattleSave.remove(BattleSave.story_path("native_replacement_test"))
	var scene := (
		(load("res://scenes/sandbox/battle_sandbox.tscn") as PackedScene).instantiate()
		as BattleSession
	)
	scene.experimental_assault = true
	var hud := scene._hud
	hud.menu.allow_quit = false
	tree.root.add_child(scene)
	await _replacement_frames(scene, 3)
	hud.menu.hide()
	scene._story.open = true
	scene._story.profile = StoryProfile.new()
	scene._story.profile.name = "native_replacement_test"
	scene._story.profile.completed = PackedStringArray([scene.db.story.start])
	scene._story.dirty = true
	await _replacement_frames(scene, 2)
	hud.story._select("ridge_pass")
	hud.story._deploy.pressed.emit()
	await _replacement_frames(scene, 3)
	scene.ticker.paused = true
	hud.campaign_panel._advance.pressed.emit()
	await _replacement_frames(scene, 3)
	assert_true(scene.runner.live != null, "Ridge opens on the native owner")
	if scene.runner.live != null:
		await _drive_replacement(scene)
	BattleSave.remove(BattleSave.story_path("native_replacement_test"))
	scene.queue_free()
	await frames(3)


func _drive_replacement(scene: BattleSession) -> void:
	var panel := scene._hud.engines
	var start_room := scene.world.assault_player.engine_room(scene.world)
	assert_eq(start_room, 0)
	assert_true(panel._purchase.disabled)
	var reject := AssaultPlayerCommand.hire_engine(scene.world.tick + 1, &"ladder")
	var owner := scene.runner.live.owner
	var packet := PackedInt64Array([C.BUY_ENGINE, SiegeSession.ENGINES.find(&"ladder")])
	var tick := scene.world.tick + 1
	assert_false(owner._native.call(&"accepts", owner._generation, tick, packet) as bool)
	var initial_proof := BattleSave.Proof.claim(scene.world)
	var initial_orders := scene.replay.commands.size()
	assert_false(scene.runner.queue_command(reject), "a full rack rejects a purchase")
	panel._purchase.pressed.emit()
	await _replacement_frames(scene, 1)
	assert_eq(scene.replay.commands.size(), initial_orders)
	assert_eq(BattleSave.Proof.claim(scene.world), initial_proof)

	# Send the same genuine Ridge attack as the logistics fixture through SimCommand.
	# Issue it one command per tick; this test does not require the mixed batch parser.
	var world := scene.world
	var native := scene.runner
	var gate := world.siege.fortress.gate_index
	var opening: Array[SimCommand] = []
	var sent: Array[int] = []
	for machine: SiegeMachine in world.siege.machines:
		var target := (
			gate - world.siege.fortress.lane_stride if machine.profile.mode == &"access" else gate
		)
		opening.append(AssaultPlayerCommand.order_engine(1, machine.id, target))
		sent.append(machine.id)
	for squad: SimSquad in world.allied_squads(1):
		opening.append(
			AttackMoveCommand.create(1, PackedInt32Array([squad.id]), world.siege.keep.point)
		)
	for command: SimCommand in opening:
		command.tick = world.tick + 1
		var count := scene.replay.commands.size()
		scene._submit(command)
		assert_eq(scene.replay.commands.size(), count + 1)
		native.start(1)
		native.collect()
	while (
		native.live.stopped.is_empty()
		and native.live.winner == SimWorld.NO_WINNER
		and world.assault_player.engine_room(world) == 0
		and world.tick < world.siege.assault_end
	):
		native.start(8)
		native.collect()
	assert_false(world.cpp_failed)
	assert_eq(world.cpp_ticks, world.tick)
	assert_true(world.assault_player.engine_room(world) > 0, "a battle-caused vacancy is required")
	if world.assault_player.engine_room(world) == 0 or native.live.winner != SimWorld.NO_WINNER:
		return
	var saw_loss := false
	for id: int in sent:
		var original := world.siege.get_machine(id)
		saw_loss = saw_loss or (original != null and not original.active())
	assert_true(saw_loss, "an original engine became spent or was destroyed in battle")

	await _replacement_frames(scene, 2)
	var row := -1
	for index in panel._offers.item_count:
		if panel._offers.get_item_metadata(index) == &"ladder":
			row = index
			break
	assert_true(row >= 0)
	if row < 0:
		return
	panel._offers.select(row)
	panel._offers.item_selected.emit(row)
	await _replacement_frames(scene, 1)
	assert_false(panel._purchase.disabled)
	var before_orders := scene.replay.commands.size()
	var before_count := world.assault_player.engine_purchases
	var before_spent := world.assault_player.spent
	var price: int = world.assault_player.engine_offers[&"ladder"]
	var before_machines := world.siege.machines.size()
	panel._purchase.pressed.emit()
	await _replacement_frames(scene, 2)
	assert_eq(scene.replay.commands.size(), before_orders + 1)
	native.start(1)
	native.collect()
	assert_eq(world.assault_player.engine_purchases, before_count + 1)
	assert_eq(world.assault_player.spent, before_spent + price)
	assert_eq(world.siege.machines.size(), before_machines + 1)
	if world.siege.machines.size() != before_machines + 1:
		return
	var engine: SiegeMachine = world.siege.machines.back()
	assert_eq(engine.profile.id, &"ladder")
	assert_true(engine.active())
	var id := engine.id

	scene._on_engine_order(id, gate)
	await _replacement_frames(scene, 1)
	native.start(1)
	native.collect()
	assert_true(engine.player_ordered)
	assert_eq(engine.target_section, gate)
	assert_eq(world.assault_player.spent, before_spent + price)
	assert_eq(world.cpp_ticks, world.tick)

	var path := BattleSave.story_path(scene._story.profile.name)
	scene._save_battle()
	var saved := BattleSave.read(path)
	assert_true(saved != null and saved.latest)
	if saved == null:
		return
	assert_eq(saved.checksum, BattleSave.Proof.claim(world))
	assert_eq(BattleWitness.taken_orders(saved.replay).size(), before_orders + 2)
	scene._continue_story()
	assert_false(BattleSave.exists(path), "Continue consumed the exact valid slot")
	assert_true(scene.world != world and scene.runner.live != null)
	assert_eq(scene.world.cpp_ticks, saved.tick)
	assert_eq(BattleSave.Proof.claim(scene.world), saved.checksum)
	var restored := scene.world.siege.get_machine(id)
	assert_true(restored != null and restored.player_ordered and restored.target_section == gate)
	assert_eq(scene.world.assault_player.engine_purchases, before_count + 1)
	assert_eq(scene.world.assault_player.spent, before_spent + price)
	if BattleSave.exists(path):
		BattleSave.remove(path)


func _replacement_frames(scene: BattleSession, count: int) -> void:
	for i in count:
		await tree.process_frame
		if DisplayServer.get_name() == "headless":
			scene.call("_on_frame_pre_draw")
