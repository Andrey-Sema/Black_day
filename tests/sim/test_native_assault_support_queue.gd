extends TestCase
## Pause the actual Ridge Pass scene and exercise the same ordered HUD support signals.
## The controls use separate owners at the same legal campaign tick.

const SCENE := "res://scenes/sandbox/battle_sandbox.tscn"
const Proof = preload("res://src/core/siege_proof.gd")
const PAUSE_TICK: int = 26
const HIRED: StringName = &"militia"

var _battle: BattleSession


func after_each() -> void:
	if is_instance_valid(_battle):
		_battle.queue_free()
		await frames(2)


func test_pause_hud_accepts_individually_legal_hire_advance_and_hold() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	await _open_scene()
	if _battle.runner.live == null or not _battle._battle_active():
		fail("The campaign scene did not open under the C++ owner")
		return
	_exercise_prepared_assault()


func _exercise_prepared_assault() -> void:
	var w := _battle.world
	var engines := _ordinary_engines(w)
	assert_true(engines.size() >= 2, "the authored siege kit has two independent targets")
	if engines.size() < 2:
		return
	var order_id := engines[0]
	var hold_id := engines[1]
	var gate := w.siege.fortress.gate_index
	var price: int = w.assault_player.offers.get(HIRED, -1)
	assert_eq(w.tick, 0)
	assert_true(price > 0)
	if w.tick != 0 or price <= 0:
		return
	if not _opening(w, hold_id, gate):
		return
	if not _step(_battle.runner, PAUSE_TICK - 1):
		return
	assert_true(w.siege.get_machine(hold_id).player_ordered)
	var spent := w.assault_player.spent
	var hired := w.assault_player.hired.size()
	if _single_control(hold_id, price, 701) and _single_control(0, price, 702):
		_exercise_hud(order_id, hold_id, gate, price, spent, hired)


func _exercise_hud(
	order_id: int, hold_id: int, gate: int, price: int, spent: int, hired: int
) -> void:
	var w := _battle.world
	var proof := Proof.claim(w)
	var replay_before := BattleWitness.taken_orders(_battle.replay).size()
	var ack := _commands(_battle.runner)
	_battle._hud.reinforce.requested.emit(HIRED, price)
	_battle._hud.engines.requested.emit(order_id, gate)
	_battle._hud.engines.requested.emit(hold_id, -1)
	_battle._flush_support_orders()
	var journal := BattleWitness.taken_orders(_battle.replay)
	assert_eq(journal.size(), replay_before + 3, "three legal support signals must be accepted")
	if journal.size() != replay_before + 3:
		return
	_check_journal(journal, replay_before, order_id, hold_id, gate)
	assert_eq(w.tick, PAUSE_TICK)
	assert_eq(_commands(_battle.runner), ack, "accepted is not yet applied during the pause")
	assert_eq(w.assault_player.spent, spent)
	assert_eq(w.assault_player.hired.size(), hired)
	assert_eq(Proof.claim(w), proof)
	var pending := _reopen(_battle.runner, 703)
	if pending == null:
		return
	assert_eq(_commands(pending), ack)
	assert_eq(pending.world.assault_player.spent, spent)
	assert_eq(pending.world.assault_player.hired.size(), hired)
	assert_eq(pending.world._pending.size(), 3, "Continue restored the not-yet-applied journal")
	if not _step(_battle.runner, 1) or not _step(pending, 1):
		return
	_assert_applied(_battle.runner, ack, spent, hired, price)
	_assert_engines(w, order_id, hold_id, gate)
	assert_eq(Proof.claim(pending.world), Proof.claim(w))
	_assert_applied(pending, ack, spent, hired, price)
	_assert_engines(pending.world, order_id, hold_id, gate)
	var applied := _reopen(_battle.runner, 704)
	if applied == null:
		return
	assert_empty(applied.world._pending)
	_assert_applied(applied, ack, spent, hired, price)
	_assert_engines(applied.world, order_id, hold_id, gate)
	if _step(pending, 1) and _step(applied, 1):
		assert_eq(applied.world.assault_player.spent, spent + price, "no double charge")
		assert_eq(applied.world.assault_player.hired.size(), hired + 1, "no duplicate squad")
		assert_eq(Proof.claim(applied.world), Proof.claim(pending.world))


func _open_scene() -> void:
	_battle = (load(SCENE) as PackedScene).instantiate() as BattleSession
	_battle._hud.menu.allow_quit = false
	tree.root.add_child(_battle)
	await _frames(3)
	_battle._hud.options.native_battles = true
	_battle._hud.menu.hide()
	_battle._story.profile = StoryProfile.new()
	_battle._story.profile.name = "ridge_support_pause_test"
	_battle._story.profile.completed = PackedStringArray([_battle.db.story.start])
	_battle._story.request("deploy", "ridge_pass")
	await _frames(3)
	_battle.ticker.paused = true
	_battle._hud.campaign_panel._advance.pressed.emit()
	await _frames(3)
	_battle.set_process(false)
	_battle.runner.collect()


func _frames(count: int) -> void:
	for i: int in count:
		await tree.process_frame
		if DisplayServer.get_name() == "headless":
			_battle.call("_on_frame_pre_draw")


static func _ordinary_engines(w: SimWorld) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for engine: SiegeMachine in w.siege.machines:
		if engine.active() and engine.profile.mode in [&"ram", &"lob", &"ball"]:
			ids.append(engine.id)
	return ids


func _opening(w: SimWorld, engine: int, gate: int) -> bool:
	var initial := Proof.claim(w)
	for cmd: SimCommand in [
		AssaultPlayerCommand.hold_engine(1, engine), AssaultPlayerCommand.hire(1, HIRED)
	]:
		assert_eq(cmd.validate(w), "", "a legal action can still be out of phase")
		var accepted := _battle.runner.queue_command(cmd)
		assert_false(accepted, "the imported owner's tick-zero opening contract stays narrow")
		if accepted:
			return false
	assert_eq(Proof.claim(w), initial)
	assert_empty(BattleWitness.taken_orders(_battle.replay))
	var advance := AssaultPlayerCommand.order_engine(1, engine, gate)
	if not _battle.runner.queue_command(advance):
		fail("A legal opening approach order was refused")
		return false
	_battle.replay.record(advance)
	return _step(_battle.runner, 1)


func _single_control(engine_id: int, price: int, gen: int) -> bool:
	var runner := _reopen(_battle.runner, gen)
	if runner == null:
		return false
	var w := runner.world
	var spent := w.assault_player.spent
	var hired := w.assault_player.hired.size()
	var cmd: AssaultPlayerCommand
	if engine_id > 0:
		cmd = AssaultPlayerCommand.hold_engine(w.tick + 1, engine_id)
	else:
		cmd = AssaultPlayerCommand.hire(w.tick + 1, HIRED)
	assert_eq(cmd.validate(w), "", "standalone GDS command is legal")
	if not runner.queue_command(cmd):
		fail("Single post-opening command refused: %s" % str(cmd.to_dict()))
		return false
	var ack := _commands(runner)
	if not _step(runner, 1):
		return false
	assert_eq(_commands(runner), ack + 1)
	var expected_price := 0 if engine_id > 0 else price
	var expected_count := 0 if engine_id > 0 else 1
	var applied := (
		_commands(runner) == ack + 1
		and w.assault_player.spent == spent + expected_price
		and w.assault_player.hired.size() == hired + expected_count
		and (engine_id <= 0 or not w.siege.get_machine(engine_id).player_ordered)
	)
	assert_true(applied, "The individual support order must have its actual game effect")
	return applied


func _check_journal(
	journal: Array[SimCommand], first: int, order_id: int, hold_id: int, gate: int
) -> void:
	for offset: int in 3:
		var cmd := journal[first + offset] as AssaultPlayerCommand
		assert_true(cmd != null)
		if cmd == null:
			return
		assert_eq(cmd.queued_at, PAUSE_TICK)
		assert_eq(cmd.queued_order, first + offset)
		assert_eq(cmd.tick, PAUSE_TICK + 1)
		match offset:
			0:
				assert_eq(cmd.action, AssaultPlayerCommand.Action.HIRE)
				assert_eq(cmd.kind, HIRED)
			1:
				assert_eq(cmd.action, AssaultPlayerCommand.Action.ADVANCE)
				assert_eq(cmd.engine_id, order_id)
				assert_eq(cmd.section, gate)
			2:
				assert_eq(cmd.action, AssaultPlayerCommand.Action.HOLD)
				assert_eq(cmd.engine_id, hold_id)


func _assert_applied(
	runner: SimRunner, before_ack: int, spent: int, hired: int, price: int
) -> void:
	var w := runner.world
	assert_eq(_commands(runner), before_ack + 3)
	assert_eq(w.cpp_ticks, PAUSE_TICK + 1)
	assert_eq(w.assault_player.spent, spent + price)
	assert_eq(w.assault_player.hired.size(), hired + 1)


func _assert_engines(w: SimWorld, order_id: int, hold_id: int, gate: int) -> void:
	assert_true(w.siege.get_machine(order_id).player_ordered)
	assert_eq(w.siege.get_machine(order_id).target_section, gate)
	assert_false(w.siege.get_machine(hold_id).player_ordered)


func _reopen(original: SimRunner, gen: int) -> SimRunner:
	var saved := _read_checkpoint(original, gen)
	if saved == null:
		return null
	var state := CampaignCodec.decode(saved.campaign, _battle.db, true, true)
	assert_true(state != null and state.audit().is_empty())
	if state == null or not state.audit().is_empty():
		return null
	var runner := SimRunner.new(BattleSetup.from_replay(_battle.db, saved.replay), false)
	if not runner.begin_assault(state, gen):
		fail("Fresh owner refused the signed Ridge save")
		return null
	var orders := BattleWitness.taken_orders(saved.replay)
	if not runner.live.restore(runner.world, saved.tick, orders, saved.checksum):
		fail("Continue refused the accepted signed order journal")
		return null
	assert_eq(Proof.claim(runner.world), saved.checksum)
	assert_empty(runner.world.validate())
	return runner


func _read_checkpoint(original: SimRunner, gen: int) -> BattleSave:
	var path := "user://ridge-stress-support-%d.json" % gen
	if BattleSave.exists(path):
		fail("The isolated test save already exists")
		return null
	var signed_state := CampaignCodec.encode(_battle._campaign.state)
	var result := BattleSave.write(original.world, _battle.replay, 0, signed_state, "", path)
	assert_eq(result, OK)
	if result != OK:
		return null
	var saved := BattleSave.read(path)
	BattleSave.remove(path)
	assert_true(saved != null and saved.latest)
	if saved == null or not saved.latest:
		return null
	assert_eq(saved.tick, original.world.tick)
	assert_eq(saved.checksum, Proof.claim(original.world))
	return saved


func _step(runner: SimRunner, count: int) -> bool:
	var expected := runner.world.tick + count
	runner.start(count)
	runner.collect()
	var w := runner.world
	var okay := not w.cpp_failed and w.tick == expected and w.cpp_ticks == expected
	assert_true(okay, runner.live.stopped)
	assert_empty(w.validate())
	return okay


static func _commands(runner: SimRunner) -> int:
	return DataConvert.to_int(runner.live.owner.frame().get("commands"), -1)
