extends TestCase
## The display adapter on the real native owner (SiegeSession / NativeSiegeSession, PR #174):
## events the view takes, at uneven frame pacing, must equal the GDScript reference battle's
## events tick for tick, and the wall breach must arrive once. Skipped while the owner is not
## in this build (no siege_session.gd or no native library).

const SESSION: String = "res://src/sim/siege/siege_session.gd"
const GENERATION: int = 301


func _owner_script() -> GDScript:
	if not ResourceLoader.exists(SESSION) or not NativeBridge.enabled:
		return null
	if not NativeBridge.available() or not ClassDB.class_exists(&"NativeSiegeSession"):
		return null
	return load(SESSION) as GDScript


## The reference battle exactly as test_native_siege_session.gd builds it.
func _reference(db: GameDB, seed_value: int, spawns: Array, duration: int) -> SimWorld:
	var w := SimWorld.new(db, seed_value, BattleSetup.FIELD)
	w.native = null
	w.soldier_batch = null
	w.grid.target_mirror = null
	w.attacker_controlled = true
	w.army_balance = true
	w.siege = SiegeBattle.new(db.siege, w.bounds)
	w.siege.assault_end = duration
	for row: Array in spawns:
		var squad := w.spawn_squad(
			row[0] as StringName,
			row[1] as int,
			row[2] as Vector2,
			Vector2.RIGHT if row[1] == 0 else Vector2.LEFT,
			row[3] as int if row.size() == 4 else 1
		)
		squad.stance = SimSquad.Stance.HOLD_GROUND
	return w


func _same(a: SimEvent, b: SimEvent) -> bool:
	return (
		[
			a.type,
			a.source_id,
			a.source_team,
			a.target_id,
			a.amount,
			a.from,
			a.to,
			a.source_z,
			a.target_z,
			a.ranged,
			a.critical,
			a.projectile_kind
		]
		== [
			b.type,
			b.source_id,
			b.source_team,
			b.target_id,
			b.amount,
			b.from,
			b.to,
			b.source_z,
			b.target_z,
			b.ranged,
			b.critical,
			b.projectile_kind
		]
	)


func test_native_events_reach_the_view_once_and_match_the_reference() -> void:
	var script := _owner_script()
	if script == null:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# The gate breach scenario of test_native_siege_session.gd (index 7).
	var spawns: Array = [[&"swordsman", 0, Vector2(550, 300)]]
	for x in 6:
		for y in 4:
			spawns.append([&"musketeer", 1, Vector2(1190 + 40 * x, 275 + 30 * y)])
	var breached := _check(script, db, spawns, GENERATION)
	assert_true(breached > 0, "the wall fell in the breach scenario")
	# Six against six with bows, then with clubs: several events on most ticks.
	var volleys: Array = [
		[&"archer", 0, Vector2(1390, 190), 6], [&"archer", 1, Vector2(1610, 193), 6]
	]
	assert_eq(_check(script, db, volleys, GENERATION + 10), 0, "no wall work")
	var melee: Array = [
		[&"militia", 0, Vector2(1450, 190), 6], [&"militia", 1, Vector2(1490, 190), 6]
	]
	assert_eq(_check(script, db, melee, GENERATION + 20), 0, "no wall work")


## Runs one battle on the owner and the reference; returns the number of breaches seen.
func _check(script: GDScript, db: GameDB, spawns: Array, generation: int) -> int:
	var duration := 400
	var owner: Object = script.call(&"start", db, 71, generation, spawns, duration, true)
	assert_true(owner != null, "owner started")
	if owner == null:
		return -1
	var w := _reference(db, 71, spawns, duration)
	var display := SiegeDisplay.new()
	assert_true(display.begin(generation))
	var expected: Array[SimEvent] = []
	var expected_ticks := PackedInt64Array()
	var breach_ticks := PackedInt64Array()
	var got: Array[SiegeDisplayEvent] = []
	var frames := 0
	var since_take := 0
	while w.siege.winner == -1 and w.tick < duration:
		var standing := PackedInt64Array()
		for segment in w.siege.fortress.segments:
			standing.append(segment.hp)
		var stepped: bool = owner.call(&"step", PackedInt64Array())
		assert_true(stepped, "step %d" % (w.tick + 1))
		w.step()
		for i in standing.size():
			if standing[i] > 0 and w.siege.fortress.segments[i].hp == 0:
				breach_ticks.append(w.tick)
		for e in w.events:
			if e.type <= SimEvent.Type.IMPACT:
				expected.append(e)
				expected_ticks.append(w.tick)
		var frame: Dictionary = owner.call(&"frame")
		assert_eq(display.publish(frame), SiegeDisplay.Result.ACCEPTED, "tick %d" % w.tick)
		since_take += 1
		# Draw after 1, 2, 3, 4, 5, 1... ticks, and read twice now and then.
		if since_take >= 1 + frames % 5:
			var update := display.take()
			assert_eq(update.frame.tick, w.tick, "newest snapshot")
			assert_eq(update.frame.snapshot, frame.snapshot, "the owner's snapshot")
			got.append_array(update.events)
			if frames % 3 == 0:
				assert_true(display.take().events.is_empty(), "re-read")
			frames += 1
			since_take = 0
	got.append_array(display.take().events)
	var combat: Array[SiegeDisplayEvent] = []
	var breaches := PackedInt64Array()
	for i in got.size():
		assert_eq(got[i].serial, i + 1, "ordered without repeats")
		if got[i].kind == SiegeDisplayEvent.Kind.BREACH:
			breaches.append(got[i].tick)
		else:
			combat.append(got[i])
	assert_eq(combat.size(), expected.size(), "event count")
	var first_bad := -1
	for i in mini(combat.size(), expected.size()):
		if combat[i].tick != expected_ticks[i] or not _same(combat[i].event, expected[i]):
			first_bad = i
			break
	assert_eq(first_bad, -1, "events equal the reference's, tick for tick")
	assert_eq(breaches, breach_ticks, "breach once, on the reference's tick")
	var stats := display.stats()
	assert_eq(stats[&"mismatched"], 0, "per-tick events agree with the owner's running count")
	assert_eq(stats[&"gap_ticks"], 0)
	# A new battle: the old owner's frames are refused at once.
	assert_true(display.begin(generation + 1))
	assert_eq(display.publish(owner.call(&"frame") as Dictionary), SiegeDisplay.Result.STALE)
	assert_true(display.take().events.is_empty(), "nothing of the old siege")
	return breaches.size()
