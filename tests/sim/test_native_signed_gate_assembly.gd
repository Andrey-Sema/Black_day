extends TestCase
## Exact signed Salt Road and White Mill sources and ordinary paid preparations.
## Accepted mixed orders through the open north gate must finish together.
## No increased speed/HP, edit of the world, stored replacement purses, or test funding.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const GEN := 126600


func test_signed_salt_mixed_north_group_does_not_abandon_a_body() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_check_north("salt_road", 1337, Vector2(332, -504), PackedInt32Array([10, 1]), true)


func test_signed_white_mill_north_pike_archer_group_does_not_abandon_a_body() -> void:
	if not NativeBridge.enabled or not NativeBridge.available():
		return
	_check_north("white_mill", 1959, Vector2(332, 32), PackedInt32Array([1, 5]), false)


# gdlint: disable=max-returns
func _check_north(
	scene: String, seed: int, center: Vector2, ids: PackedInt32Array, vest: bool
) -> void:
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	var state := Play.new(db)._story_from_predecessor(scene).prepare(db, scene)
	assert_true(state != null and state.verified)
	if state == null:
		return
	for building: String in ["house", "market", "smithy", "barracks"]:
		if not state.working(building):
			assert_eq(state.build(db, building), "")
	if vest:
		assert_eq(HeroProgress.equip(state, 10, HeroProgress.Gear.VEST, db), "")
	assert_eq(CampaignDeployment.post(state, db, ids, center + Vector2(0, 220)), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	assert_eq(replay.rng_seed, seed)
	var w := BattleSetup.from_replay(db, replay)
	var r := SimRunner.new(w, false)
	if not r.begin_defense(state, GEN + seed):
		fail(SiegeRefusal.text())
		return
	var gate := w.siege.fortress.segment(38)
	assert_eq(w.siege.fortress.center(gate), center)
	assert_false(gate.passable())
	var picked := PackedInt32Array()
	for id: int in ids:
		picked.append(DataConvert.to_int(w.supplies.deployment[id]))
	assert_eq(picked, ids)
	if not _open(r, replay, gate):
		return
	# At t6 the only open entrance is north. Both squads are given one ordinary move.
	var move := MoveCommand.create(6, picked, center + Vector2(0, -240))
	if not _order(r, replay, move):
		return
	var missing := _until_outside(r, picked, gate)
	assert_empty(missing, "living selected bodies left inside: %s" % [missing])
	if (
		missing.is_empty()
		and _order(r, replay, MoveCommand.create(w.tick + 1, picked, center + Vector2(0, 220)))
	):
		missing = _until_outside(r, picked, gate, false)
		assert_empty(missing, "living selected bodies left outside: %s" % [missing])
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(r.live.dropped, 0)
	assert_eq(r.live.stopped, "")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + seed + 1), "")


func _open(r: SimRunner, replay: Replay, gate: SiegeSegment) -> bool:
	for action: SiegeCommand.Action in [
		A.LOWER_GRATE, A.OPEN_GATE, A.CLOSE_GATE, A.RAISE_GRATE, A.OPEN_GATE
	]:
		if not _order(r, replay, SiegeCommand.create(r.world.tick + 1, action, gate.index)):
			return false
	return gate.passable() and r.world.tick == 5


func _order(r: SimRunner, replay: Replay, cmd: SimCommand) -> bool:
	if not r.queue_command(cmd):
		fail("valid order refused: " + r.refusal)
		return false
	replay.record(cmd)
	r.start(1)
	r.collect()
	return not r.world.cpp_failed


func _until_outside(
	r: SimRunner, ids: PackedInt32Array, gate: SiegeSegment, outside: bool = true
) -> Array:
	var w := r.world
	var fort := w.siege.fortress
	var center := fort.center(gate)
	var direction := fort.outward(gate) * (1.0 if outside else -1.0)
	var clearance := fort.deck_half_width(gate)
	var missing := []
	var deadline := w.tick + 1600
	while w.tick < deadline:
		r.start(5)
		r.collect()
		missing.clear()
		for id: int in ids:
			var squad := w.get_squad(id)
			if squad == null:
				missing.append(["squad absent", id])
				continue
			for unit: SimUnit in squad.members:
				if unit.hp <= 0 or (unit.pos - center).dot(direction) <= clearance:
					missing.append(
						[id, unit.id, unit.pos, unit.hp, unit.target_id, squad.order, squad.anchor]
					)
		if missing.is_empty() or w.cpp_failed or r.last_tick_count <= 0:
			break
	return missing
