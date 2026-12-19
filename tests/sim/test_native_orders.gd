extends TestCase
## Short end-to-end checks for applied commands on the C++ assault owner.

const GEN := 7311
const Checked = preload("res://src/core/siege_checked_state.gd")
var runner: SimRunner
var reference: SimWorld


func _setup() -> bool:
	var db := GameDB.load_default(20)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	reference = BattleSetup.from_replay(db, replay)
	reference.native = null
	reference.soldier_batch = null
	reference.grid.target_mirror = null
	runner = SimRunner.new(BattleSetup.from_replay(db, replay), false)
	if not NativeBridge.enabled or not NativeBridge.available():
		if OS.get_cmdline_user_args().has("--require-native"):
			fail("--require-native: C++ extension unavailable or disabled")
		else:
			print("native orders skipped: C++ extension unavailable or disabled")
		return false
	var admitted := runner.begin_assault(state, GEN)
	assert_true(admitted, "C++ assault owner did not admit Ridge Pass")
	if admitted:
		print("native orders: admitted C++ owner generation %d" % GEN)
	return admitted


func _submit(cmd: SimCommand) -> bool:
	if not runner.queue_command(cmd) or not reference.queue_command(cmd):
		fail("rejected %s at tick %d" % [cmd.get_kind(), runner.world.tick])
		return false
	return true


func _step() -> bool:
	reference.step()
	runner.start(1)
	runner.collect()
	if runner.world.cpp_ticks != reference.tick or runner.world.cpp_failed:
		fail("native tick stopped: %s" % runner.live.stopped)
		return false
	var actual := runner.live.owner.snapshot()
	var expected := Checked.new().capture(reference, GEN)
	if actual != expected:
		for i in mini(actual.size(), expected.size()):
			if actual[i] != expected[i]:
				fail(
					(
						"native tick %d field %d: %d != %d"
						% [reference.tick, i, actual[i], expected[i]]
					)
				)
				return false
		fail("native snapshot length differs at tick %d" % reference.tick)
		return false
	print("native orders: applied C++ tick %d" % runner.world.cpp_ticks)
	return true


func test_group_move_queue_and_cancel() -> void:
	if not _setup():
		return
	var army := reference.allied_squads(1)
	var ids := PackedInt32Array([army[0].id, army[2].id])
	var point := army[0].anchor + Vector2(-147.25, 67.5)
	if not _submit(MoveCommand.create(1, ids, point)):
		return
	if not _submit(
		RetreatCommand.create(1, ids, point + Vector2(95, 20), FormationPlan.Arrangement.LINE, true)
	):
		return
	if not _step():
		return
	for id in ids:
		var squad := runner.world.get_squad(id)
		assert_eq(squad.order, SimSquad.Order.MOVE)
		assert_eq(squad.order_queue.size(), 1)
		if not squad.order_queue.is_empty():
			assert_eq(squad.order_queue[0].kind, SimSquad.Order.RETREAT)
	if not _submit(MoveCommand.create(2, ids, point + Vector2(-40, 50))):
		return
	if not _step():
		return
	for id in ids:
		assert_eq(runner.world.get_squad(id).order, SimSquad.Order.MOVE)
		assert_true(runner.world.get_squad(id).order_queue.is_empty())


func test_attack_and_queued_attack_move() -> void:
	if not _setup():
		return
	var squad := reference.allied_squads(1)[0]
	var target := reference.allied_squads(0)[0]
	var ids := PackedInt32Array([squad.id])
	if not _submit(AttackCommand.create(1, ids, target.id)):
		return
	if not _submit(
		AttackMoveCommand.create(
			1, ids, squad.anchor + Vector2(-160, 30), FormationPlan.Arrangement.LINE, true
		)
	):
		return
	if not _step():
		return
	var actual := runner.world.get_squad(squad.id)
	assert_eq(actual.order, SimSquad.Order.ATTACK)
	assert_eq(actual.order_target_id, target.id)
	assert_eq(actual.order_queue.size(), 1)
	if not actual.order_queue.is_empty():
		assert_eq(actual.order_queue[0].kind, SimSquad.Order.ATTACK_MOVE)


func test_formation_and_stance() -> void:
	if not _setup():
		return
	var squad := reference.allied_squads(1)[0]
	var ids := PackedInt32Array([squad.id])
	if not _submit(SetFormationCommand.create(1, ids, FormationDef.Kind.LOOSE)):
		return
	if not _submit(SetStanceCommand.create(1, ids, SimSquad.Stance.DEFENSIVE)):
		return
	if not _step():
		return
	var actual := runner.world.get_squad(squad.id)
	assert_eq(actual.formation, FormationDef.Kind.LOOSE)
	assert_eq(actual.stance, SimSquad.Stance.DEFENSIVE)


func test_owner_rejects_when_native_disabled() -> void:
	var db := GameDB.load_default(20)
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = 71
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var enabled := NativeBridge.enabled
	NativeBridge.enabled = false
	var world := BattleSetup.from_replay(db, replay)
	var trial := SimRunner.new(world, false)
	var admitted := trial.begin_assault(state, GEN)
	NativeBridge.enabled = enabled
	assert_false(admitted, "disabled native owner must not be admitted")
	assert_true(trial.live == null, "disabled native owner must not be attached")
	assert_eq(world.cpp_ticks, 0)
	print("native orders: disabled owner correctly refused")
