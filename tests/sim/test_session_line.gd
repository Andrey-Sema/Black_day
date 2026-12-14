extends TestCase
## Ordinary real commands, alternating a projected view with an independent replay.
const Rec = preload("res://src/core/siege_checked_state.gd")
const GEN := 3151
var _runner: SimRunner
var _ref: SimWorld
var _capture := Rec.new()


func _setup(seed_value: int) -> bool:
	var db := GameDB.load_default(20)
	var saved := StoryProfile.new()
	saved.completed.append(db.story.start)
	var state := saved.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	assert_true(CampaignBattle.begin(state, false))
	var setup := CampaignBattle.scenario(state, db)
	_ref = BattleSetup.from_replay(db, setup)
	_ref.native = null
	_ref.soldier_batch = null
	_ref.grid.target_mirror = null
	_runner = SimRunner.new(BattleSetup.from_replay(db, setup), false)
	var admitted := _runner.begin_assault(state, GEN)
	assert_eq(admitted, NativeBridge.enabled and NativeBridge.available())
	return admitted


func _same(tick: int) -> bool:
	var a := _runner.live.owner.snapshot()
	var b := _capture.capture(_ref, GEN)
	if a != b:
		for j in mini(a.size(), b.size()):
			if a[j] != b[j]:
				fail("t%d [%d] cpp:%d gd:%d" % [tick, j, a[j], b[j]])
				return false
		fail("t%d sizes %d/%d" % [tick, a.size(), b.size()])
		return false
	return true


func _play(command: SquadCommand, ticks: int) -> bool:
	if not _runner.queue_command(command) or not _ref.queue_command(command):
		fail("rejected %s t%d" % [command.get_kind(), command.tick])
		return false
	for n in ticks:
		_ref.step()
		_runner.start(1)
		_runner.collect()
		if _runner.world.tick != _ref.tick or not _same(_ref.tick):
			return false
		for id in command.squad_ids:
			var actual := _runner.world.get_squad(id)
			var expected := _ref.get_squad(id)
			if actual == null or expected == null:
				if actual != expected:
					fail("removed squad mismatch at t%d, id=%d" % [_ref.tick, id])
					return false
				continue
			if not _posture(actual, expected, id):
				return false
			if not expected.is_alive():
				continue
			if (
				actual.order != expected.order
				or (
					expected.order != SimSquad.Order.NONE
					and (
						actual.order_point != expected.order_point
						or actual.order_facing != expected.order_facing
					)
				)
				or actual.order_prioritize_keep != expected.order_prioritize_keep
			):
				fail(
					(
						"s%d t%d %s/%s face %s/%s"
						% [
							id,
							_ref.tick,
							actual.order_point,
							expected.order_point,
							actual.order_facing,
							expected.order_facing
						]
					)
				)
				return false
	return true


func test_single_squad_exact_pointer_and_late_redirect() -> void:
	if not _setup(71):
		return
	var first := _ref.allied_squads(1)[0]
	var ids := PackedInt32Array([first.id])
	var p := first.anchor + Vector2(-147.375, 67.625)
	if not _play(MoveCommand.create(1, ids, p), 43):
		return
	assert_true(_play(AttackMoveCommand.create(44, ids, p + Vector2(-73.5, 51.125)), 132))


func test_unsorted_selection_keep_and_edge() -> void:
	if not _setup(1785):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[4].id, army[0].id, army[2].id])
	if not _play(MoveCommand.create(1, ids, _ref.bounds.end - Vector2(0.125, 1.25)), 57):
		return
	assert_true(
		_play(AttackMoveCommand.create(58, ids, _ref.siege.keep.point + Vector2(1.5, 2.25)), 241)
	)


func test_orders_rejected_before_clock_event_roster_or_replay_queue() -> void:
	if not _setup(71):
		return
	var id := _ref.allied_squads(1)[0].id
	var ids := PackedInt32Array([id])
	var p := Vector2(1500.5, 260.75)
	var before := _runner.live.owner.snapshot()
	for cmd: SimCommand in [
		RetreatCommand.create(1, ids, p, FormationPlan.Arrangement.SQUARE, true),
		MoveCommand.create(1, ids, p, FormationPlan.Arrangement.SQUARE),
		MoveCommand.create(1, PackedInt32Array([id, id]), p),
		MoveCommand.create(1, PackedInt32Array([id, _ref.allied_squads(0)[0].id]), p),
		MoveCommand.create(1, PackedInt32Array([id, 50000]), p),
		AttackMoveCommand.create(1, ids, Vector2.INF),
	]:
		assert_false(_runner.queue_command(cmd))
		assert_eq(_runner.world._pending.size(), 0)
		assert_eq(_runner.live._packet.size(), 0)
		assert_true(_runner.live.owner.snapshot() == before)
	var op := SiegeSession.Command.LINE_MOVE
	for bad: Array in [
		[op, 1, 0x7fc00000, 0, id, 0],
		[op, 1, 0, 0, id, 2],
		[op, 2, 0, 0, id, 1],
		[op, 2, 0, 0, id, 1, id, 1],
	]:
		var owner := _runner.live.owner
		assert_eq(owner._native.call(&"accepts", GEN, 1, PackedInt64Array(bad)), false)
		assert_true(owner.snapshot() == before)
	assert_true(_play(MoveCommand.create(1, ids, p), 10))


func test_column_and_wrapped_line_on_every_assault_squad() -> void:
	if not _setup(71):
		return
	var ids := PackedInt32Array()
	for s in _ref.allied_squads(1):
		ids.append(s.id)
	var point := FormationPlan.center_of(_ref.allied_squads(1))
	if not _play(MoveCommand.create(1, ids, point, FormationPlan.Arrangement.COLUMN), 60):
		return
	assert_true(_play(MoveCommand.create(61, ids, Vector2(point.x - 215.25781, point.y)), 68))


func test_loose_same_definition_and_attack_selected_squad() -> void:
	if not _setup(71):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[3].id, army[0].id])
	var point := army[0].anchor + Vector2(-124.375, 21.75)
	if not _play(SetFormationCommand.create(1, ids, FormationDef.Kind.LOOSE), 8):
		return
	if not _play(MoveCommand.create(9, ids, point), 45):
		return
	if not _play(SetFormationCommand.create(54, ids, FormationDef.Kind.TIGHT), 7):
		return
	var target := _ref.allied_squads(0)[1]
	assert_true(_play(AttackCommand.create(61, ids, target.id), 3740))


func test_squad_focus_and_layout_invalid_inputs_do_not_change_members() -> void:
	if not _setup(1785):
		return
	var army := _ref.allied_squads(1)
	var target := _ref.allied_squads(0)[0]
	var ids := PackedInt32Array([army[0].id])
	var mixed := PackedInt32Array([army[0].id, target.id])
	var before := _runner.live.owner.snapshot()
	for bad: SimCommand in [
		AttackCommand.create(1, mixed, target.id, true),
		SetStanceCommand.create(1, mixed, SimSquad.Stance.AGGRESSIVE),
		AttackCommand.create(1, ids, army[1].id),
		AttackCommand.create(1, ids, 999999),
		AttackCommand.create(1, mixed, target.id),
		SetFormationCommand.create(1, mixed, FormationDef.Kind.LOOSE),
		SetFormationCommand.create(1, PackedInt32Array([ids[0], ids[0]]), FormationDef.Kind.LOOSE),
	]:
		assert_false(_runner.queue_command(bad))
		assert_true(_runner.live.owner.snapshot() == before)
		assert_eq(_runner.world._pending.size(), 0)
	var everybody := PackedInt32Array()
	for squad in army:
		everybody.append(squad.id)
	assert_false(
		_runner.queue_command(SetFormationCommand.create(1, everybody, FormationDef.Kind.TURTLE))
	)
	assert_true(_play(AttackCommand.create(1, ids, target.id), 190))


func test_turtle_on_a_late_purchased_shield_squad() -> void:
	if not _setup(71):
		return
	for i in 100:
		_ref.step()
	_runner.start(100)
	_runner.collect()
	if not _same(100):
		return
	var hire := AssaultPlayerCommand.hire(101, &"pavise")
	if not _runner.queue_command(hire) or not _ref.queue_command(hire):
		fail("Ridge purchase rejected")
		return
	_ref.step()
	_runner.start(1)
	_runner.collect()
	if not _same(101):
		return
	var squad := _ref.assault_player.hired.back() as SimSquad
	var ids := PackedInt32Array([squad.id])
	if not _play(SetFormationCommand.create(102, ids, FormationDef.Kind.TURTLE), 4):
		return
	assert_eq(_runner.world.get_squad(squad.id).formation, FormationDef.Kind.TURTLE)
	assert_true(_play(AttackMoveCommand.create(106, ids, _ref.siege.keep.point), 500))


func test_shifted_line_retreat_attack_and_replacement() -> void:
	if not _setup(71):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[3].id, army[1].id])
	var point := army[1].anchor
	var foe := _ref.allied_squads(0)[0].id
	var line := FormationPlan.Arrangement.LINE
	for cmd: SquadCommand in [
		MoveCommand.create(1, ids, point + Vector2(-112, 45), line, true),
		RetreatCommand.create(2, ids, point, line, true),
		AttackMoveCommand.create(3, ids, point + Vector2(-48.5, -10), line, true),
		AttackCommand.create(4, ids, foe, true)
	]:
		if not _play(cmd, 1):
			return
	assert_eq(army[1].order_queue.size(), 3)
	if not _play(SetStanceCommand.create(5, ids, SimSquad.Stance.DEFENSIVE), 280):
		return
	assert_eq(army[1].order_queue.size(), 0)
	assert_eq(army[1].order, SimSquad.Order.ATTACK)
	if not _play(MoveCommand.create(285, ids, point, line, true), 1):
		return
	if not _play(RetreatCommand.create(286, ids, point), 60):
		return
	assert_eq(army[1].order_queue.size(), 0)


func test_advance_on_stance_and_cancel() -> void:
	if not _setup(1785):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[0].id, army[2].id, army[4].id])
	var start := army[0].anchor
	if not _play(SetStanceCommand.create(1, ids, SimSquad.Stance.AGGRESSIVE), 400):
		return
	assert_true(army[0].anchor != start)
	if not _play(SetStanceCommand.create(401, ids, SimSquad.Stance.DEFENSIVE), 200):
		return
	assert_true(_play(SetStanceCommand.create(601, ids, SimSquad.Stance.HOLD_GROUND), 60))


func _queued(actual: SimSquad, expected: SimSquad, id: int) -> bool:
	if not expected.is_alive():
		return true
	if (
		actual.stance != expected.stance
		or actual.order_queue.size() != expected.order_queue.size()
		or actual.has_hold_point != expected.has_hold_point
	):
		fail("stance/queue/hold mismatch on %d at %d" % [id, _ref.tick])
		return false
	for index in expected.order_queue.size():
		var a := actual.order_queue[index]
		var b := expected.order_queue[index]
		if (
			a.kind != b.kind
			or a.point != b.point
			or a.facing != b.facing
			or a.target_id != b.target_id
			or a.prioritize_keep != b.prioritize_keep
		):
			fail("queue mismatch on %d at %d" % [id, _ref.tick])
			return false
	return true


func test_paused_click_order_and_batch_rejection() -> void:
	if not _setup(71):
		return
	var army := _ref.allied_squads(1)
	var ids := PackedInt32Array([army[0].id, army[3].id])
	var point := army[0].anchor + Vector2(-149.5, 67)
	var line := FormationPlan.Arrangement.LINE
	for cmd: SquadCommand in [
		MoveCommand.create(1, ids, point, line),
		RetreatCommand.create(1, ids, point + Vector2(104.5, 23.25), line, true),
		SetStanceCommand.create(1, ids, SimSquad.Stance.AGGRESSIVE)
	]:
		assert_true(_runner.queue_command(cmd))
		assert_true(_ref.queue_command(cmd))
	var packet := _runner.live._packet.duplicate()
	assert_eq(packet[0], SiegeSession.Command.SQUAD_BATCH)
	assert_eq(packet[1], 3)
	var mixed := PackedInt32Array([ids[1], _ref.allied_squads(0)[0].id])
	assert_false(_runner.queue_command(MoveCommand.create(1, mixed, point, line, true)))
	assert_eq(_runner.world._pending.size(), 3)
	assert_true(_runner.live._packet == packet)
	var before := _runner.live.owner.snapshot()
	for index: int in [1, 2, 3, 4, packet.size() - 1]:
		var bad := packet.duplicate()
		bad[index] = 99999999
		assert_false(_runner.live.owner.step(bad))
		assert_true(before == _runner.live.owner.snapshot())
	assert_true(_play(AttackMoveCommand.create(1, ids, point + Vector2(10, -15), line, true), 180))


func _posture(actual: SimSquad, expected: SimSquad, id: int) -> bool:
	if (
		actual.formation != expected.formation
		or actual.order_target_id != expected.order_target_id
		or actual.spacing() != expected.spacing()
		or actual.projectile_damage_factor != expected.projectile_damage_factor
		or actual.speed_factor != expected.speed_factor
	):
		fail(
			(
				"s%d t%d posture/focus mismatch f%d/%d target %d/%d"
				% [
					id,
					_ref.tick,
					actual.formation,
					expected.formation,
					actual.order_target_id,
					expected.order_target_id
				]
			)
		)
		return false
	return _queued(actual, expected, id)
