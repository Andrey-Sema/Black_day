extends TestCase
## The display adapter on the real native owner (SiegeSession / NativeSiegeSession, PR #174),
## beside the GDScript reference battle, with the drawing taking 1..5 ticks per frame:
## - always: the one snapshot read per job is the reference's tick, soldier for soldier;
## - once the owner publishes its event queue (display_events, display stream v1): the view
##   gets every combat event of the reference, tick for tick, once and in order, and the
##   breach as the owner's own notice on the reference's tick.
## Skipped while the owner is not in this build (no siege_session.gd or no native library).

const SESSION: String = "res://src/sim/siege/siege_session.gd"
const GENERATION: int = 301


func _owner_script() -> GDScript:
	if not ResourceLoader.exists(SESSION) or not NativeBridge.enabled:
		return null
	if not NativeBridge.available() or not ClassDB.class_exists(&"NativeSiegeSession"):
		return null
	return load(SESSION) as GDScript


## What answers display_events(): the session, or its native owner; null without a queue.
static func _queue_of(owner: Object) -> Object:
	if owner.has_method(&"display_events"):
		return owner
	var native: Variant = owner.get(&"_native")
	if native is Object and (native as Object).has_method(&"display_events"):
		return native
	return null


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


func test_native_owner_through_the_display() -> void:
	var script := _owner_script()
	if script == null:
		return
	var db := GameDB.load_default(SimWorld.TICK_RATE)
	# The gate breach scenario of test_native_siege_session.gd (index 7).
	var spawns: Array = [[&"swordsman", 0, Vector2(550, 300)]]
	for x in 6:
		for y in 4:
			spawns.append([&"musketeer", 1, Vector2(1190 + 40 * x, 275 + 30 * y)])
	_check(script, db, spawns, GENERATION, true)
	# Six against six with bows, then with clubs: several events on most ticks.
	var volleys: Array = [
		[&"archer", 0, Vector2(1390, 190), 6], [&"archer", 1, Vector2(1610, 193), 6]
	]
	_check(script, db, volleys, GENERATION + 10, false)
	var melee: Array = [
		[&"militia", 0, Vector2(1450, 190), 6], [&"militia", 1, Vector2(1490, 190), 6]
	]
	_check(script, db, melee, GENERATION + 20, false)


## Runs one battle on the owner and the reference through a SiegeDisplay. Returns
## [ticks, jobs, snapshots read, events taken (-1 without a queue), breaches taken].
func _check(
	script: GDScript, db: GameDB, spawns: Array, generation: int, breaks: bool
) -> PackedInt64Array:
	var duration := 400
	var owner: Object = script.call(&"start", db, 71, generation, spawns, duration, true)
	assert_true(owner != null, "owner started")
	if owner == null:
		return PackedInt64Array()
	var queue := _queue_of(owner)
	var w := _reference(db, 71, spawns, duration)
	var display := SiegeDisplay.new()
	assert_true(display.begin(generation))
	var expected: Array[SimEvent] = []
	var expected_ticks := PackedInt64Array()
	var breach_ticks := PackedInt64Array()
	var got: Array[SiegeDisplayEvent] = []
	var jobs := 0
	while w.siege.winner == -1 and w.tick < duration:
		for i in 1 + jobs % 5:
			if w.siege.winner != -1 or w.tick >= duration:
				break
			var standing := PackedInt64Array()
			for segment in w.siege.fortress.segments:
				standing.append(segment.hp)
			var stepped: bool = owner.call(&"step", PackedInt64Array())
			assert_true(stepped, "step %d" % (w.tick + 1))
			w.step()
			for k in standing.size():
				if standing[k] > 0 and w.siege.fortress.segments[k].hp == 0:
					breach_ticks.append(w.tick)
			for e in w.events:
				if e.type <= SimEvent.Type.IMPACT:
					expected.append(e)
					expected_ticks.append(w.tick)
		jobs += 1
		var packets: Array[PackedInt64Array] = []
		if queue != null:
			packets.append(queue.call(&"display_events", generation, display.cursor(), 100000))
		var snapshot: PackedInt64Array = owner.call(&"snapshot")
		assert_eq(display.publish(snapshot, packets), SiegeDisplay.Result.ACCEPTED, "job %d" % jobs)
		var update := display.take()
		assert_true(update.fresh, "a new snapshot every job")
		_same_soldiers(update.frame, w)
		got.append_array(update.events)
		if jobs % 3 == 0:
			assert_true(display.take().events.is_empty(), "re-read")
	var taken := -1
	var breaches := PackedInt64Array()
	if queue != null:
		taken = _compare(got, expected, expected_ticks, breaches)
		assert_eq(breaches, breach_ticks, "breach: the owner's notice, on the reference's tick")
		assert_eq(display.stats()[&"lost_events"], 0)
	assert_eq(not breach_ticks.is_empty(), breaks, "the reference wall fell as expected")
	# A new battle: the old owner's snapshots are refused at once.
	assert_true(display.begin(generation + 1))
	var late: Array[PackedInt64Array] = []
	assert_eq(
		display.publish(owner.call(&"snapshot") as PackedInt64Array, late),
		SiegeDisplay.Result.STALE
	)
	assert_true(display.take().frame == null, "nothing of the old siege")
	return PackedInt64Array([w.tick, jobs, jobs, taken, breaches.size()])


## The drawn snapshot is the reference's tick: the same live soldiers, health and places.
func _same_soldiers(frame: SiegeDisplayFrame, w: SimWorld) -> void:
	assert_eq(frame.tick, w.tick, "the newest tick")
	var actors := frame.layout.actors()
	var ids: PackedInt64Array = actors.ids
	var hp: PackedInt32Array = actors.hp
	var positions: PackedVector2Array = actors.positions
	var same := ids.size() == w.units.size()
	for i in mini(ids.size(), w.units.size()):
		var u := w.units[i]
		same = same and ids[i] == u.id and hp[i] == u.hp and positions[i] == u.pos
	assert_true(same, "soldiers at tick %d" % w.tick)


## Combat events taken against the reference's; notices go to [param breaches] by tick.
func _compare(
	got: Array[SiegeDisplayEvent],
	expected: Array[SimEvent],
	ticks: PackedInt64Array,
	breaches: PackedInt64Array
) -> int:
	var combat: Array[SiegeDisplayEvent] = []
	for i in got.size():
		assert_eq(got[i].serial, i + 1, "ordered without repeats")
		if got[i].kind == SiegeDisplayEvent.Kind.COMBAT:
			combat.append(got[i])
		elif got[i].notice == SiegeEventStream.BREACH:
			breaches.append(got[i].tick)
	assert_eq(combat.size(), expected.size(), "event count")
	var first_bad := -1
	for i in mini(combat.size(), expected.size()):
		if combat[i].tick != ticks[i] or not _same(combat[i].event, expected[i]):
			first_bad = i
			break
	assert_eq(first_bad, -1, "events equal the reference's, tick for tick")
	return combat.size()
