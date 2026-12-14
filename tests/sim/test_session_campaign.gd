extends TestCase
## Real CampaignBattle setup; only the explicit legacy talk=false replay rule differs.
## This is not acceptance of the default (speaking) campaign.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const C = SiegeSession.Command
const GEN := 1412


func _ridge(db: GameDB, seed_value: int, talk := false) -> SimWorld:
	var profile := StoryProfile.new()
	profile.completed.append(db.story.start)
	var state := profile.prepare(db, "ridge_pass")
	state.seed_value = seed_value
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	replay.setup["talk"] = talk
	var world := BattleSetup.from_replay(db, replay)
	world.native = null
	world.grid.target_mirror = null
	world.soldier_batch = null
	return world


## Same orders as profile_story_assault, before either solver takes a step.
func _orders(w: SimWorld) -> PackedInt64Array:
	var packet := PackedInt64Array()
	for machine in w.siege.machines:
		var section := w.siege.fortress.gate_index
		if machine.profile.mode == &"access":
			section -= w.siege.fortress.lane_stride
		var cmd := AssaultPlayerCommand.order_engine(1, machine.id, section)
		if cmd.validate(w).is_empty():
			assert_true(w.queue_command(cmd))
			packet.append_array(PackedInt64Array([C.ADVANCE_ENGINE, machine.id, section, 0]))
	for squad in w.allied_squads(1):
		var point := w.siege.keep.point
		var cmd := AttackMoveCommand.create(1, PackedInt32Array([squad.id]), point)
		assert_true(w.queue_command(cmd))
		packet.append_array(PackedInt64Array([C.ATTACK_MOVE, squad.id, point.x, point.y]))
	return packet


func _same(w: SimWorld, owner: SiegeSession, rec: RefCounted) -> bool:
	var a: PackedInt64Array = rec.call(&"capture", w, GEN)
	var b := owner.snapshot()
	if a == b:
		return true
	for j in mini(a.size(), b.size()):
		if a[j] != b[j]:
			fail("Ridge %d t%d [%d]: %d != %d" % [w.rng_seed, w.tick, j, a[j], b[j]])
			return false
	fail("Ridge t%d: sizes %d/%d" % [w.tick, a.size(), b.size()])
	return false


func _compare(seed_value: int, ticks: int, assault: bool) -> void:
	var db := GameDB.load_default(20)
	var source := _ridge(db, seed_value)
	assert_eq(source.squads.size(), 29)
	assert_eq(source.units.size(), 192 if seed_value == 71 else 190)
	var recorder := Recorder.new()
	var original := recorder.capture(source, GEN)
	var owner := SiegeSession.start_expedition(source, GEN)
	assert_true(recorder.capture(source, GEN) == original)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("Ridge %d refused" % seed_value)
		return
	var w := _ridge(db, seed_value)
	if not _same(w, owner, recorder):
		return
	var packet := _orders(w) if assault else PackedInt64Array()
	if assault:
		assert_eq(packet.size(), 64)
	for i in ticks:
		if not owner.step(packet if i == 0 else PackedInt64Array()):
			fail("Ridge %d aborted t%d" % [seed_value, i + 1])
			return
		w.step()
		if not _same(w, owner, recorder):
			return
	assert_eq(owner.frame().commands, 16 if assault else 0)
	assert_true(recorder.capture(source, GEN) == original)


func test_real_roster_and_guard_idling() -> void:
	_compare(71, 45, false)


func test_real_ridge_assault_seed_71() -> void:
	_compare(71, 1160, true)


func test_real_ridge_assault_seed_1785() -> void:
	_compare(1785, 1160, true)


func test_refuse_live_dialogue_running_world_or_invalid_order_bundle() -> void:
	var db := GameDB.load_default(20)
	var spoken := _ridge(db, 71, true)
	assert_true(spoken.talk != null)
	assert_true(SiegeSession.start_expedition(spoken, GEN) == null)
	var w := _ridge(db, 71)
	var owner := SiegeSession.start_expedition(w, GEN)
	w.step()
	assert_true(SiegeSession.start_expedition(w, GEN) == null)
	if owner == null:
		return
	var before := owner.snapshot()
	for invalid: Array in [
		[C.HIRE, 0],
		[C.ADVANCE_ENGINE, 1, 9, 0, C.ADVANCE_ENGINE, 1, 8, 0],
		[C.ADVANCE_ENGINE, 1, 9, 0, C.ATTACK_MOVE, 1, 320, 812],
		[C.ADVANCE_ENGINE, 1, 9, 0, C.HIRE, 0],
		[C.ATTACK_MOVE, 18, 320, 812, C.ATTACK_MOVE, 18, 320, 812]
	]:
		assert_false(owner.step(PackedInt64Array(invalid)))
		assert_true(owner.snapshot() == before)
	assert_true(owner.step())
