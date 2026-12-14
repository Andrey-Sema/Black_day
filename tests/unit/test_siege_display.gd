extends TestCase
## The siege display adapter (docs/performance/siege_cpp/DISPLAY_ADAPTER.md) driven by the
## stand-in owner: newest snapshot for drawing, one-shot events once and in order, no leaks
## between battles.


## Steps [param source] [param ticks] times and publishes every step, like the owner's thread.
func _run(source: SiegeTestSource, display: SiegeDisplay, ticks: int) -> void:
	for i in ticks:
		assert_true(source.step(), "step %d" % i)
		assert_eq(display.publish(source.frame()), SiegeDisplay.Result.ACCEPTED, "publish %d" % i)


## Amounts of every event tick 1..[param last] emits (t * 100 + i, see SiegeTestSource).
func _expected(first: int, last: int) -> PackedInt64Array:
	var out := PackedInt64Array()
	for t in range(first, last + 1):
		for i in t % 3:
			out.append(t * 100 + i)
	return out


func _amounts(events: Array[SiegeDisplayEvent]) -> PackedInt64Array:
	var out := PackedInt64Array()
	for item in events:
		if item.kind == SiegeDisplayEvent.Kind.COMBAT:
			out.append(item.event.amount)
	return out


func test_layout_reads_the_owner_snapshot() -> void:
	var source := SiegeTestSource.new(7, 4)
	source.step()
	source.step()
	var layout := SiegeSnapshotLayout.read(source.snapshot())
	assert_true(layout.valid, "valid")
	assert_eq(layout.generation, 7, "generation")
	assert_eq(layout.tick, 2, "tick")
	assert_eq(layout.section_hp.size(), 4, "sections")
	assert_eq(layout.actor_count, 2, "actors")
	var actors := layout.actors()
	assert_eq((actors.positions as PackedVector2Array)[1], Vector2(398, 200), "position bits")
	var events := layout.events()
	assert_eq(events.size(), 2, "tick 2 emits two")
	assert_eq(events[0].type, SimEvent.Type.FIRE, "kind")
	assert_eq(events[1].amount, 201, "amount")
	assert_eq(events[1].to, Vector2(398, 200.5), "point bits")
	assert_true(events[0].ranged and events[0].projectile_kind == UnitDef.Projectile.ARROW)


func test_layout_refuses_other_protocols_and_cut_data() -> void:
	var source := SiegeTestSource.new(1)
	source.step()
	source.step()
	var data := source.snapshot()
	assert_true(SiegeSnapshotLayout.read(data).valid, "baseline")
	source.version = 11
	assert_false(SiegeSnapshotLayout.read(source.snapshot()).valid, "unknown protocol")
	assert_false(SiegeSnapshotLayout.read(data.slice(0, 40)).valid, "cut inside the actors")
	assert_false(SiegeSnapshotLayout.read(PackedInt64Array()).valid, "empty (aborted owner)")
	var bad := data.duplicate()
	bad[14] = -3
	assert_false(SiegeSnapshotLayout.read(bad).valid, "negative section count")


func test_skipped_snapshots_keep_every_event_in_order() -> void:
	var source := SiegeTestSource.new(1)
	source.breaches = {5: 2}
	var display := SiegeDisplay.new()
	assert_true(display.begin(1))
	# The view draws once while the owner runs nine ticks (a slow frame): it sees tick 9 and
	# all events of ticks 1..9, not just those of the snapshot it draws.
	_run(source, display, 9)
	var update := display.take()
	assert_eq(update.frame.tick, 9, "newest snapshot")
	assert_true(update.fresh, "fresh")
	assert_eq(_amounts(update.events), _expected(1, 9), "every tick, in order")
	var serial := 0
	var breaches := 0
	for item in update.events:
		assert_eq(item.serial, serial + 1, "serials without gaps")
		serial = item.serial
		assert_eq(item.generation, 1, "generation")
		if item.kind == SiegeDisplayEvent.Kind.BREACH:
			breaches += 1
			assert_eq([item.tick, item.section], [5, 2], "breach of tick 5")
	assert_eq(breaches, 1, "one breach")
	_run(source, display, 2)
	update = display.take()
	assert_eq(update.frame.tick, 11)
	assert_eq(_amounts(update.events), _expected(10, 11), "then only what is new")
	assert_eq(update.events[0].serial, serial + 1, "serials continue")
	assert_eq(display.stats()[&"gap_ticks"], 0)
	assert_eq(display.stats()[&"mismatched"], 0)


func test_reading_again_repeats_nothing() -> void:
	var source := SiegeTestSource.new(3)
	var display := SiegeDisplay.new()
	display.begin(3)
	_run(source, display, 4)
	var first := display.take()
	assert_eq(_amounts(first.events), _expected(1, 4))
	var again := display.take()
	assert_true(again.frame == first.frame, "the same snapshot to draw again")
	assert_false(again.fresh, "not fresh")
	assert_true(again.events.is_empty(), "no event twice")
	assert_true(display.latest() == first.frame, "peek")
	# The producer publishing the same or an older frame again changes nothing either.
	var frame := source.frame()
	assert_eq(display.publish(frame), SiegeDisplay.Result.REPEATED)
	assert_true(display.take().events.is_empty(), "republished frame adds no events")
	_run(source, display, 1)
	assert_eq(display.latest().tick, 5)
	assert_eq(display.publish(frame), SiegeDisplay.Result.REPEATED, "older tick")
	assert_eq(_amounts(display.take().events), _expected(5, 5))
	assert_eq(display.stats()[&"repeated"], 2)


func test_unpublished_steps_are_counted_not_invented() -> void:
	var source := SiegeTestSource.new(1)
	var display := SiegeDisplay.new()
	display.begin(1)
	_run(source, display, 2)
	for i in 3:
		source.step()  # ticks 3..5 never published: their events are gone
	_run(source, display, 1)
	var update := display.take()
	assert_eq(_amounts(update.events), _expected(1, 2) + _expected(6, 6), "nothing made up")
	var stats := display.stats()
	assert_eq(stats[&"gap_ticks"], 3, "gap")
	assert_eq(stats[&"lost_events"], _expected(3, 5).size(), "lost events")
	assert_eq(stats[&"mismatched"], 0)


func test_breach_after_a_repair_is_new() -> void:
	var source := SiegeTestSource.new(1)
	source.breaches = {3: 1, 9: 1}
	source.repairs = {6: 1}
	var display := SiegeDisplay.new()
	display.begin(1)
	_run(source, display, 12)
	var ticks := PackedInt64Array()
	for item in display.take().events:
		if item.kind == SiegeDisplayEvent.Kind.BREACH:
			ticks.append(item.tick)
	assert_eq(ticks, PackedInt64Array([3, 9]), "a wall down stays one event until repaired")


func test_a_new_battle_never_shows_the_old_one() -> void:
	var old := SiegeTestSource.new(4)
	var display := SiegeDisplay.new()
	display.begin(4)
	_run(old, display, 5)
	# The old siege's events were not taken before the battle changed: they are dropped.
	assert_true(display.begin(5), "next battle")
	assert_eq(display.latest(), null, "no old snapshot to draw")
	var update := display.take()
	assert_true(update.frame == null and update.events.is_empty(), "nothing of battle 4")
	# The old owner finishing a step on its thread after the switch is refused.
	old.step()
	assert_eq(display.publish(old.frame()), SiegeDisplay.Result.STALE)
	var fresh := SiegeTestSource.new(5)
	_run(fresh, display, 2)
	old.step()
	assert_eq(display.publish(old.frame()), SiegeDisplay.Result.STALE)
	update = display.take()
	assert_eq(update.frame.generation, 5)
	assert_eq(update.frame.tick, 2)
	assert_eq(_amounts(update.events), _expected(1, 2), "only the new battle, from its start")
	assert_eq(update.events[0].serial, 1, "serials restart")
	for item in update.events:
		assert_eq(item.generation, 5)
	# A reused or older generation is refused: its frames could be the old battle's.
	assert_false(display.begin(5), "same generation")
	assert_false(display.begin(4), "older generation")
	assert_eq(display.current_generation(), 5, "still battle 5")
	display.end()
	assert_eq(display.publish(fresh.frame()), SiegeDisplay.Result.CLOSED, "closed")
	assert_eq(display.take().frame, null)


func test_refused_frames_leave_the_last_good_snapshot() -> void:
	var source := SiegeTestSource.new(2)
	var display := SiegeDisplay.new()
	display.begin(2)
	_run(source, display, 3)
	source.step()
	source.version = 99
	assert_eq(display.publish(source.frame()), SiegeDisplay.Result.REFUSED, "unknown protocol")
	source.version = 10
	source.abort()
	assert_eq(display.publish(source.frame()), SiegeDisplay.Result.REFUSED, "aborted owner")
	assert_eq(display.latest().tick, 3, "last good snapshot stays")
	assert_eq(_amounts(display.take().events), _expected(1, 3))
	var finished := SiegeTestSource.new(6)
	finished.finish_at = 2
	display.begin(6)
	_run(finished, display, 2)
	assert_false(finished.step(), "the owner refuses after the outcome")
	assert_eq(display.latest().winner, 0, "outcome visible")
	assert_eq(display.latest().phase, 2, "over")


func test_overflow_drops_the_oldest() -> void:
	var source := SiegeTestSource.new(1)
	var display := SiegeDisplay.new()
	display.begin(1)
	var ticks := SiegeDisplay.MAX_PENDING  # about MAX_PENDING events, never taken
	for i in ticks:
		source.step()
		display.publish(source.frame())
	var events := display.take().events
	var total := _expected(1, ticks).size()
	assert_eq(events.size(), SiegeDisplay.MAX_PENDING, "capped")
	assert_eq(display.stats()[&"overflowed"], total - SiegeDisplay.MAX_PENDING)
	assert_eq(events[-1].event.amount, ticks * 100 + ticks % 3 - 1, "newest kept")


func test_threaded_owner_and_drawing_frames() -> void:
	var source := SiegeTestSource.new(9)
	source.breaches = {40: 3}
	var display := SiegeDisplay.new()
	display.begin(9)
	var pump := SiegeDisplayPump.new(source, display)
	var seen := PackedInt64Array()
	var last_serial := 0
	var last_tick := 0
	var breaches := 0
	for job in 30:
		pump.start(1 + job % 4)  # 1..4 ticks a frame, as after a hitch
		for read in 3:  # the view reads while the worker runs, then again
			var update := display.take()
			if update.frame != null:
				assert_true(update.frame.tick >= last_tick, "snapshots never go back")
				last_tick = update.frame.tick
			for item in update.events:
				assert_eq(item.serial, last_serial + 1, "in order, no repeats")
				last_serial = item.serial
				assert_true(item.tick <= last_tick, "no event ahead of its snapshot")
				breaches += int(item.kind == SiegeDisplayEvent.Kind.BREACH)
			seen.append_array(_amounts(update.events))
		pump.wait()
	var update := display.take()
	seen.append_array(_amounts(update.events))
	var ticks := update.frame.tick
	assert_eq(ticks, 73, "every tick ran (30 jobs of 1..4)")
	assert_eq(seen, _expected(1, ticks), "every event once, in order")
	breaches += (
		update
		. events
		. filter(
			func(item: SiegeDisplayEvent) -> bool: return item.kind == SiegeDisplayEvent.Kind.BREACH
		)
		. size()
	)
	assert_eq(breaches, 1, "breach once")
	assert_eq(pump.refused, 0)
	assert_eq(display.stats()[&"gap_ticks"], 0)
