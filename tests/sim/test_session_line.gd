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
			if expected.order == SimSquad.Order.NONE or not expected.is_alive():
				continue
			if (
				actual.order != expected.order
				or actual.order_point != expected.order_point
				or actual.order_facing != expected.order_facing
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
		MoveCommand.create(1, ids, p, FormationPlan.Arrangement.LINE, true),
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
		AttackCommand.create(1, ids, target.id, true),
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
