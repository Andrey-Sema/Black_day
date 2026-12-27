extends TestCase
## Exact signed Salt Road mixed formations and smaller Linden/Bellfoundry groups.
## Accepted return must not leave individual living bodies outside the wall.
## No increased speed/HP, edit of the world, stored replacement purses, or test funding.
const Play = preload("res://tools/act1_play.gd")
const Verify = preload("res://tools/act1_defense_replay.gd")
const A := SiegeCommand.Action
const GEN := 139500


func test_five_arm_group_returns_through_north() -> void:
	_check_gate(38, Vector2(332, -504), Vector2.UP, PackedInt32Array([10, 1, 3, 5, 7]))


func test_five_arm_sortie_regroups_and_returns_through_north() -> void:
	_check_gate(
		38,
		Vector2(332, -504),
		Vector2.UP,
		PackedInt32Array([10, 1, 3, 5, 7]),
		false,
		"salt_road",
		Vector2i(1, 1)
	)


func test_support_group_returns_through_north() -> void:
	_check_gate(38, Vector2(332, -504), Vector2.UP, PackedInt32Array([10, 1, 5, 11, 12, 9]))


func test_paid_dragoon_group_returns_through_north() -> void:
	_check_gate(38, Vector2(332, -504), Vector2.UP, PackedInt32Array([10, 1, 13]), true)


func test_support_group_returns_through_south() -> void:
	_check_gate(89, Vector2(332, 2168), Vector2.DOWN, PackedInt32Array([10, 1, 5, 11, 12, 9]))


func test_paid_dragoon_group_returns_through_south() -> void:
	_check_gate(89, Vector2(332, 2168), Vector2.DOWN, PackedInt32Array([10, 1, 13]), true)


func test_linden_mixed_group_returns_through_north() -> void:
	_check_gate(
		38,
		Vector2(332, -488),
		Vector2.UP,
		PackedInt32Array([10, 1]),
		false,
		"linden_gate",
		Vector2i(1, 0)
	)


func test_linden_ordinary_group_returns_through_south() -> void:
	_check_gate(
		89,
		Vector2(332, 2152),
		Vector2.DOWN,
		PackedInt32Array([1, 5]),
		false,
		"linden_gate",
		Vector2i(0, 0)
	)


func test_bellfoundry_pikes_do_not_jam_the_south_gate() -> void:
	_check_gate(
		89,
		Vector2(332, 2192),
		Vector2.DOWN,
		PackedInt32Array([10, 1]),
		false,
		"bellfoundry",
		Vector2i(1, 0)
	)


# gdlint: disable=max-returns
func _check_gate(
	gate_id: int,
	center: Vector2,
	outward: Vector2,
	ids: PackedInt32Array,
	mounted: bool = false,
	scene: String = "salt_road",
	options: Vector2i = Vector2i(1, 0)
) -> void:
	var vest := options.x != 0
	var sortie := options.y != 0
	if not NativeBridge.enabled or not NativeBridge.available():
		return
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
	if mounted:
		assert_eq(state.hire(db, &"dragoon"), "")
	var home := center - outward * 220.0
	assert_eq(CampaignDeployment.post(state, db, ids, home), "")
	assert_empty(state.audit())
	state = CampaignCodec.decode(CampaignCodec.encode(state), db, false, true)
	assert_true(state != null and state.verified)
	if state == null:
		return
	assert_true(CampaignBattle.begin(state, false))
	var replay := CampaignBattle.scenario(state, db)
	var seed := 1337 if scene == "salt_road" else (2581 if scene == "linden_gate" else 4136)
	assert_eq(replay.rng_seed, seed)
	var w := BattleSetup.from_replay(db, replay)
	var r := SimRunner.new(w, false)
	if not r.begin_defense(state, GEN + seed + gate_id * 100 + ids.size() * 2):
		fail(SiegeRefusal.text())
		return
	var gate := w.siege.fortress.segment(gate_id)
	assert_eq(w.siege.fortress.center(gate), center)
	assert_false(gate.passable())
	assert_false(w.siege.fortress.all_gates.any(func(g: SiegeSegment) -> bool: return g.passable()))
	var picked := PackedInt32Array()
	for id: int in ids:
		picked.append(DataConvert.to_int(w.supplies.deployment[id]))
	assert_eq(picked, ids)
	var body_count := 0
	for id: int in picked:
		body_count += w.get_squad(id).members.size()
	var expected := 15 if mounted else (29 if ids.size() == 5 else 31)
	if scene != "salt_road":
		expected = 8 if vest else 15
	assert_eq(body_count, expected)
	if scene != "salt_road" or sortie:
		if not _order(r, replay, SiegeCommand.create(1, A.OPEN_GATE, gate.index)):
			return
	elif not _open(r, replay, gate):
		return
	# The selected gate is the only open entrance. Give the whole group its order.
	var destination := center + outward * 240.0
	var move: SimCommand = MoveCommand.create(w.tick + 1, picked, destination)
	if sortie:
		move = SortieCommand.from_rally(
			w.tick + 1,
			picked,
			home + outward * 30.0,
			destination,
			FormationPlan.Arrangement.LINE,
			false
		)
	if not _order(r, replay, move):
		return
	var missing := _until_outside(r, picked, gate)
	assert_empty(missing, "living selected bodies left inside: %s" % [missing])
	var back: SimCommand = MoveCommand.create(w.tick + 1, picked, home)
	if sortie:
		back = RetreatCommand.create(w.tick + 1, picked, home)
	if missing.is_empty() and _order(r, replay, back):
		missing = _until_outside(r, picked, gate, false)
		assert_empty(missing, "living selected bodies left outside: %s" % [missing])
	if sortie:
		var still_living := 0
		for id: int in picked:
			var squad := w.get_squad(id)
			if squad != null:
				for unit: SimUnit in squad.members:
					if unit.hp > 0:
						still_living += 1
		assert_eq(still_living, body_count, "sortie must not succeed by losing soldiers")
	assert_false(w.cpp_failed)
	assert_eq(w.cpp_ticks, w.tick)
	assert_eq(r.live.dropped, 0)
	assert_eq(r.live.stopped, "")
	assert_empty(w.validate())
	assert_eq(Verify.verify(state, replay, w, GEN + seed + gate_id * 100 + ids.size() * 2 + 1), "")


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
				var local := fort.ring.side_section_at(unit.pos.x, fort.outward(gate) == Vector2.UP)
				var line := fort.ring.center(local)
				if unit.hp <= 0 or (unit.pos - line).dot(direction) <= clearance:
					missing.append(
						[id, unit.id, unit.pos, unit.hp, unit.target_id, squad.order, squad.anchor]
					)
		if missing.is_empty() or w.cpp_failed or r.last_tick_count <= 0:
			break
	return missing
