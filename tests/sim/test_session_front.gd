extends TestCase
## These abilities run in Battlefront, never unconditionally in StoryAssault.
const Recorder = preload("res://tools/siege_baseline/session_snapshot.gd")
const GEN := 171
const FRONT := {
	"faction": "barons",
	"objective": "hold",
	"weather": "clear",
	"terrain": "plain",
	"layout": "plain"
}
const DURATION := 460


func _play(seed_value: int, dig: bool) -> void:
	var db := GameDB.load_default(20)
	var works: Dictionary = {"front": FRONT, "morale": true}
	var team: Array
	if dig:
		team = [[&"militia", 0, Vector2(480, 550), 1], [&"tunneler", 1, Vector2(1400, 120), 1]]
	else:
		team = [
			[&"militia", 0, Vector2(1520, 240), 1],
			[&"necromancer", 1, Vector2(1620, 240), 1],
			[&"archer", 0, Vector2(470, 555), 1]
		]
		works["wounds"] = [[1, 1]]
	var owner := SiegeSession.start(db, seed_value, GEN, team, DURATION, false, works)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("refused start %s" % str(dig))
		return
	var w := SimWorld.new(db, seed_value, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = DURATION
	w.morale = BattleMorale.new()
	w.front = Battlefront.new(db, FRONT, false)
	w.front.install(w)
	for row: Array in team:
		var facing := Vector2.RIGHT if row[1] == 0 else Vector2.LEFT
		var s := w.spawn_squad(row[0] as StringName, row[1] as int, row[2] as Vector2, facing, 1)
		s.stance = SimSquad.Stance.HOLD_GROUND
	if not dig:
		w.get_unit(1).hp = 1
	var rec := Recorder.new()
	var commands := PackedInt64Array()
	var front_start := w.siege.fortress.segments[0].hp
	if dig:
		var destination := Vector2(845, 120)
		assert_true(w.queue_command(MoveCommand.create(1, PackedInt32Array([2]), destination)))
		commands = PackedInt64Array([SiegeSession.Command.MOVE, 2, 845, 120])
	var first := -1
	for tick in range(DURATION + 1):
		if tick > 0:
			if not owner.step(commands):
				fail("refusal t%d" % tick)
				return
			commands.clear()
			w.step()
		var raw := owner.snapshot()
		var expected := rec.capture(w, GEN)
		if raw != expected:
			for at in mini(raw.size(), expected.size()):
				if raw[at] != expected[at]:
					fail(
						(
							"dig=%s t%d field %d: %d instead of %d"
							% [str(dig), tick, at, raw[at], expected[at]]
						)
					)
					return
			fail("size t%d" % tick)
			return
		if first < 0 and (w.get_squad(2).tunnel_open if dig else w.front.raised > 0):
			first = tick
		if w.get_winner() != SimWorld.NO_WINNER:
			break
	assert_true(first > 0)
	var warning := "Tunnel detected: %s" if dig else "The dead are rising"
	assert_true(
		Array(w.siege.warning_log).any(
			func(line: String) -> bool: return line.begins_with(warning.trim_suffix("%s"))
		)
	)
	if dig:
		assert_eq(first, w.get_squad(2).tunnel_ready)
		assert_true(w.get_unit(2).pos.x < w.siege.fortress.x)
		assert_eq(w.siege.fortress.segments[0].hp, front_start)
	else:
		assert_eq(w.front.raised, 1)
		assert_true(w.corpses.is_empty())
		assert_eq(w.get_squad(4).def.id, &"risen")
	assert_true(w.get_winner() != SimWorld.NO_WINNER)


func test_burrower_reaches_the_courtyard_without_a_breach() -> void:
	for seed_value: int in [71, 344]:
		_play(seed_value, true)


func test_necromancer_consumes_a_real_corpse() -> void:
	for seed_value: int in [71, 344]:
		_play(seed_value, false)


func test_tunnel_command_near_another_squad_refused_before_motion() -> void:
	var db := GameDB.load_default(20)
	var team: Array = [
		[&"militia", 0, Vector2(1000, 210), 1], [&"tunneler", 1, Vector2(1400, 120), 1]
	]
	var owner := SiegeSession.start(
		db, 71, GEN, team, DURATION, false, {"front": FRONT, "morale": true}
	)
	if not NativeBridge.enabled or not NativeBridge.available():
		assert_true(owner == null)
		return
	if owner == null:
		fail("refused isolated setup")
		return
	var initial := owner.snapshot()
	assert_false(owner.step(PackedInt64Array([SiegeSession.Command.MOVE, 2, 845, 120])))
	assert_true(initial == owner.snapshot())
	assert_true(owner.step())
