extends TestCase

const Trials = preload("res://tools/siege_baseline/defense_trials.gd")
const Checked = preload("res://src/core/siege_checked_state.gd")
const MISSION := "white_harbor"
const GENERATION := 193


func _morning(db: GameDB, cavalry: int) -> String:
	var profile := Trials.start_profile(db, MISSION)
	if profile == null or profile.prepare(db, MISSION) == null:
		fail("White Harbor route did not unlock")
		return ""
	for i in cavalry:
		var reason := profile.battle.hire(db, &"scout_rider")
		if not reason.is_empty():
			fail(reason)
			return ""
	return StoryCodec.encode(profile)


func _runner(db: GameDB, save: String, native: bool) -> SimRunner:
	var profile := StoryCodec.decode(save, db)
	if profile == null or not CampaignBattle.begin(profile.battle, false):
		return null
	var world := BattleSetup.from_replay(db, CampaignBattle.scenario(profile.battle, db))
	if not native:
		world.native = null
		world.soldier_batch = null
		world.grid.target_mirror = null
	var runner := SimRunner.new(world, false)
	if native and not runner.begin_assault(profile.battle, GENERATION):
		return null
	return runner


func _step_both(a: SimRunner, b: SimRunner, cmd: SimCommand) -> void:
	assert_true(cmd != null)
	if cmd == null:
		return
	assert_eq(cmd.validate(a.world), "")
	assert_true(a.queue_command(cmd))
	assert_true(b.queue_command(cmd))
	a.start(1)
	b.start(1)
	a.collect()
	b.collect()
	assert_eq(b.world.cpp_ticks, a.world.tick)
	assert_eq(a.world.cpp_ticks, 0)
	assert_false(b.world.cpp_failed)
	var ref := Checked.new().capture(a.world, GENERATION)
	var actual := b.live.owner.snapshot()
	if ref != actual:
		fail("t%d: %s" % [a.world.tick, str(Trials.diff(ref, actual))])


func _first_squads(world: SimWorld, n: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for s in world.allied_squads(1):
		ids.append(s.id)
		if ids.size() == n:
			break
	return ids


func test_square_action_and_queued_attack_near_edge() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var save := _morning(db, 0)
	for count: int in [4, 5]:
		var a := _runner(db, save, false)
		var b := _runner(db, save, true)
		assert_true(a != null and b != null)
		if a == null or b == null:
			return
		assert_eq(Checked.new().capture(a.world, GENERATION), b.live.owner.snapshot())
		var ids := _first_squads(a.world, count)
		assert_eq(ids.size(), count)
		ids.reverse()
		var ui := BattleOrders.new()
		_step_both(a, b, ui.action(a.world, ids, &"formation_square", false))
		ui.action(a.world, ids, &"attack_move", false)
		var edge := a.world.bounds.end - Vector2(6.25, 7.5)
		_step_both(a, b, ui.click(a.world, ids, edge, -1, true))


func test_mounted_wedge_and_mixed_wedge_rejection() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	var db := GameDB.load_default(20)
	var save := _morning(db, 4)
	for count: int in [3, 4]:
		var a := _runner(db, save, false)
		var b := _runner(db, save, true)
		assert_true(a != null and b != null)
		if a == null or b == null:
			return
		var mounted := PackedInt32Array()
		var foot := -1
		for s in a.world.allied_squads(1):
			if s.def.has_tag(&"cavalry") and mounted.size() < count:
				mounted.append(s.id)
			elif not s.def.has_tag(&"cavalry"):
				foot = s.id
		assert_eq(mounted.size(), count)
		assert_true(foot >= 0)
		var mixed := mounted.duplicate()
		mixed.append(foot)
		var invalid := MoveCommand.create(1, mixed, Vector2.ZERO, FormationPlan.Arrangement.WEDGE)
		assert_true(not invalid.validate(a.world).is_empty())
		assert_false(b.queue_command(invalid))
		assert_eq(Checked.new().capture(a.world, GENERATION), b.live.owner.snapshot())
		var ui := BattleOrders.new()
		_step_both(a, b, ui.action(a.world, mounted, &"formation_wedge", false))
		var edge := a.world.bounds.position + Vector2(33.25, 14.5)
		_step_both(a, b, ui.click(a.world, mounted, edge, -1, true))
